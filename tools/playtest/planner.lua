-- planner.lua -- the bot plans each player phase (#510 step 9; the plan comment's "The
-- planner"). Its own chunk, pure: no emu, SYM or harness global, so test_bot.lua drives it
-- with a fake sight.
-- How a decision here is written (ADR 0396): an ordering of the game's outcomes, never a ban,
-- except one the game itself makes; a new rule passes that record's five tests first.
--
-- One call plans the phase from the board as it stands (botrun calls it again after every act:
-- a receding horizon, so a miss, a kill or a newly seen enemy is planned around at once):
--   1. Propose: Bot.candidates -- per unit its attacks, breach, Talks, Rescues and Drops, heal,
--      Vulnerary, march, hold, retreat, Seize, each read from the game, each with its end
--      tile's exposure.
--   2. Search: a beam over which unit acts next and how. A partial plan is scored by expected
--      values from the game's forecasts: damage dealt, the chance to kill, the counter's chance
--      to kill our unit, HP healed, and what the plan does to every goal still open (goals.lua:
--      each one's worth x chance, the ground toward it, a Visit or Talk taking it, an attack
--      on a recruit losing it, the win closing the rest) -- less each moved unit's standing
--      exposure: its chance to die and the
--      HP it loses if every enemy that reaches its tile strikes it (an enemy the plan kills
--      does not; the HP is the plan's).
--      Without it the beam ranked only what a unit does, and every plan it kept was the
--      exposed one: the judge then had nothing safe to pick (ch03, 2026-10-27).
--      A plan that opens a door, breaks a wall or kills an enemy gives its later units the acts
--      from the tiles that change adds to their reach, read on the board it leaves (menusFor,
--      sight.changed; ADR 0431): the doorway, the room behind it and a dead enemy's tile are
--      tiles the board's own listing never had.
--   3. Judge: the best FINAL complete plans each meet the enemy phase the game's own AI would
--      play against them (sight.enemyPhase), which replaces the exposure estimate: they pay
--      for each unit's chance to die there (a green one's when it spoils the clear, M.greenPaid;
--      a recruit our counter fells loses its goal; a unit whose death ends the game costs the
--      chapter), its
--      expected damage. A unit left where an unseen red the chapter placed or brought on may
--      reach it also meets that red's strike, by the chance the red is there (Bot.fogRead):
--      part of its chance to die (ADR 0529).
--      The plans are then ranked, not summed (ADR 0384): one whose protected units (every
--      blue, and any unit whose death ends the game) each die at no more than the style's cap
--      (M.CAPS) outranks any that does not. With none under it, the one least likely to end
--      the game is played, then (once the stall reading fired) one that advances, then, within
--      one cap of the least excess, the one that forfeits fewer goals (ADR 0520), then the least
--      over the cap, and it is labelled. Under the cap,
--      the plan that forfeits fewer goals for good (the completion ledger, goals.lua), then
--      the likelier win, then the more turns gained toward each unit's goal, then the judged
--      score.
--      More are judged beside them: on a Defeat Boss map the assault (every unit that
--      reaches the boss strikes it, heaviest first -- a combination the beam's per-unit cut
--      never tries), the advance (each unit's act that gains the most ground toward its goal,
--      which the beam's judged score can cut while the rank puts it first), the Seize when
--      the game offers it (the rest holding: the beam must not hide the win from the rank),
--      each ledger goal's offered Talk, Visit or chest no plan above holds, the plans without
--      the Seize while a goal is feasible and every plan above seizes (ADR 0405), and on a
--      stalled board (opts.stalled) each unit's best act that changes the board, of which the
--      best is played: a careful player that has stopped making progress takes the least it
--      must.
--      The enemy phase is played both ways where a counter may kill a striker (its tile
--      freed for the next), while the rarer way is at least sight's SPLIT_FLOOR of the phase
--      (ADR 0411), and once per way each uncertain kill can go, up to
--      BRANCH of them (an enemy the likeliest way keeps may die, one it removes may live), a way
--      splitting only while that kill's rarer side is at least the same floor of the whole
--      plan, and each phase told its way's share so its splits are bounded alike (ADR 0415).
--      Last, the
--      best plan is mended: each unit it may lose tries its other acts (a green one, the acts
--      of the player units that could save it; a recruit, the acts of the units it strikes), the
--      rest of the plan kept, and those are judged too. At an irreversible transition (M.triggers:
--      a door opened or a wall struck, a first step into a seen boss's reach, a scripted wave
--      landing before the phase after within reach of our units, ADR 0525) the best M.FINAL
--      plans each meet a second enemy phase, our army's reply played between
--      (sight.nextPhase): all of them or none, within M.LOOK_DECISION calls a decision and
--      opts.budget.attempt left of M.LOOK_ATTEMPT, else skipped and tagged. Each protected
--      unit's death chance becomes that of dying in either phase, and those plans are ranked
--      again among themselves.
--      Apart from that, a unit a plan's judged phase strikes, that the turn between cannot heal
--      back to the HP it has now, is read on M.WEAR enemy phases with its HP carried and the
--      army's heals between (the wear, ADR 0421, 0495), within its own budget of
--      M.WEAR_DECISION and M.WEAR_ATTEMPT calls.
--   4. The best plan's first act is returned, and the plan with it: botrun plays the plan's
--      next act after each one unless M.surprise finds the board off what the plan expected
--      (a miss, a kill, a death, a newly seen enemy), and only then plans again. Judging is
--      most of a plan's cost, and an act that went as expected leaves the plan as good as it
--      was.
-- Honesty: outcomes are odds (each exchange played by the game every way its rolls can go,
-- sight.lua's `played`; several composed by sight.odds), never the game's next random numbers; an enemy the player cannot see is in no plan (Bot.candidates and
-- sight.enemyPhase skip it); the enemy's choices are the game's own AI.
-- Styles are a risk cap each (M.CAPS), and weights (M.WEIGHTS) that order the beam and the plans
-- under the cap: how much a unit's death costs against progress.
--
-- api: Planner.plan(Bot, board, sight, style, opts) -> the first act of the best plan
-- (bot.lua's action shape) or nil when no unit can act, and the plan's record { score, acts
-- (an attack act carries `die`: its counter's chance to kill the attacker),
-- expect, enemies, brings (the reds its own doors and walls bring out from under a roof: id ->
-- the index of the act that opens it; M.surprise expects each from that act on), judged,
-- predict (each blue and green unit's phase; `green` marks one, `fog` the fog read's chance to
-- kill a blue one, on the played plan only (Bot.fogRead; its protected entry's `die` holds it,
-- this entry's `die` is the phase's alone, ADR 0529); and `strikers` the ids of the enemies
-- that strike it in the judged phase, sorted; and each recruit our counter may kill: `recruit`
-- marks one, `die` that chance, `struck` the ids of player units it strikes, sorted),
-- kind = "beam"|"assault"|"bait"|"advance"|"seize"|"goal"|"lone"|"nowin"|"nofell"|"shut"|"unstall"|"mend"|"rest"|"heal"|"spare",
-- considered = every plan judged, best first: { judged, acts (its key list, M.keysOf), kind, rank,
-- seizes, extended (it met the lookahead's second phase), lookWin (that phase's win, below),
-- played (the one played), rejected (why
-- not: "over_cap", "outranked", "stalled", "idle"), weights (its judged phase's likeliest ways'
-- chances) },
-- rank = what plans are compared by (M.outranks): { admitted, idle (opts.idle only: 1 for a plan
-- that does not advance the level, 0 for one that does; ADR 0439),
-- forfeits (how many ledger goals it closes for good, every owed recruit with no feasible row it
-- risks, and every spoiling theft: Goals.forfeited, ADR 0475), fell_recruit (the summed chance the
-- plan's own blows, our strike or our counter, fell an owed recruit: a forfeit that leaves her
-- alive, to be Talked later, outranks one our units cause; and the chance the judged phase kills
-- a unit the plan's own act loads that a retry saw it load, #849), complete (its chance to end the
-- chapter), progress (the turns it cuts from each unit's way to its goal, summed), behind
-- (whole turns short of the most progress judged), green_die (allied greens' summed death
-- chance), value (the judged score), game_over (the chance a unit whose death ends the game
-- dies), first_game_over / first_max_exceed / first_sum_exceed (those read on the next enemy
-- phase alone, kept from admit()'s first call: what the over-cap order reads first), over_band
-- (over the cap only, M.rebase's: the whole style caps its first_max_exceed is above the anchor,
-- the least first excess of the allowed over-cap ranks that rank first on game over and idle;
-- forfeits rank within a band, ADR 0520; nil where rebase had no cap),
-- max_exceed, sum_exceed, max_die, sum_die, hp_left, wear (the wear's summed later
-- deaths) and wear_unread (1 when the wear's budget skipped a plan with worn units: its
-- `wear` is unknown), both recorded, neither ranked (ADR 0517), admitted1 / admitted2 (the
-- verdict of each admission stage, `admitted` the decision's stage's), admit_stage (on the
-- played plan: the stage that admitted it, 0 for a fallback; ADR 0517), fog (the fog read's
-- summed chance to kill, where the chapter goes on: recorded, ranked through each unit's death,
-- ADR 0529), key }, forfeited = the ids it
-- closes (a row's, "owed:<unit id>" or "stolen:<unit id>"), ledger = Goals.ledger's rows as the plan leaves them (what it forfeits `closed`),
-- seizeJudged / seizeAdmitted = whether any plan judged took the Seize, and one within the
-- cap, stuck = Bot.candidates' record of the goals units are blocked from, fallback =
-- "FALLBACK_SACRIFICE" when no plan was under the cap, protected = each protected unit's
-- { id, charId, die, counter (the part of `die` that is the counters to the plan's own acts),
-- branches = { { p, die } } per way the judged phase went, cap, second (the
-- lookahead's second phase's chance, when extended; `die` then counts both, but for a unit the
-- wear read, whose `die` is the wear's reading of the later phases alone), capDie (the next
-- phase's death alone, except a unit a retry remembers losing, read over two phases: ADR 0514;
-- what stage 2 of admission, the over-cap order and botrun's grading read: ADR 0470, 0515),
-- capWear (what stage 1 reads: `die` as the wear left it, ADR 0517; absent where the wear
-- added nothing), wear (what the
-- phases after the next add for a unit the turn between cannot heal back, and `phases` how
-- many were read: ADR 0421, 0495, M.WEAR; `die` counts it) }, lookahead =
-- { trigger = the kinds M.triggers found | nil, remembered (a unit the retry remembers losing on
-- the field, Timeline.lossesFrom), extended, skipped, passed (a plan that outranked the best one
-- asked the second phase and found no room left), calls, deep, wear (the wear's calls, ADR
-- 0421), wear_skipped (its plans past the budget) }, audit = the
-- failure audit's (FR-020): { offered_n = how many acts Bot.candidates offered, mend_rounds =
-- { before, now } (whether a plan judged without the mend's later rounds was under the cap,
-- and whether the played one is: #510 PR A), visibility =
-- { seen, fogged } (the red units on the field), budget = { exhausted (the lookahead skipped),
-- averaged } }, branched
-- = the uncertain kills its judged phase played both ways, averaged = the ones past BRANCH left
-- to the likeliest way, opts = { stalled = bool, idle (botrun's quiet reached M.GOAL_QUIET), lows
-- (botrun's least turns read per goal id this attempt: the idle rule's march exemption, #698), sent,
-- tried, explored, neverSeen (all Bot.candidates'), quietGoals = the ledger ids
-- no unit has neared for M.GOAL_QUIET readings (botrun's rule 1, ADR 0403) } | nil,
-- explore = every Visit and Chest offered: { id, charId, x, y, kind, die (its standing chance
-- to die), played, judgedDie (the judged phase's, when played) }, goals = the recruit, village
-- or chest each unit was sent to: { id, x, y }, goalWorth = what it does to each open goal
-- (goals.lua): { id, kind, gold, worth, before, after (its chance after the judged phase),
-- closes },
-- nearest = the progress record's near half (botrun's rec.progress), sorted by id: { id, turns }
-- for "objective" (its nearest unit's turns) and each feasible or stalled visit, chest or
-- recruit row of the ledger (its best taker's turns), in ctx.turnsTo turns,
-- march = one row a unit sent to a goal that can act (M.marchRecord): why its turns to it did or
-- did not shrink,
-- winFell = the judged phase's chance our counter ends the chapter, lookWin = the lookahead's
-- second phase's win (#641, M.secondRead's `won`) when it read one: { won, gain (what it adds to
-- the rank's value, never to `judged`), worth (goalWorth's rows with it) }, talks = the charIds any
-- unit was offered a Talk to, sorted, seizable = whether any unit was offered the Seize,
-- gentle = the recruit-sparing acts the board's menus offered, read before the PER_UNIT cut ({ unit,
-- act, slot, x, y, target }; #730),
-- seizes = whether this plan takes it }, and what the call cost, over every plan it judged (a
-- call that finds no plan judged some too): { phases (the enemy phases judged), averaged (the
-- uncertain kills left to the likeliest way past BRANCH), unsplit (the counter kills those phases
-- left unsplit below sight's SPLIT_FLOOR, summed over them), unjoined (the most Talked recruits
-- any judged phase found no blue slot for: taken off, no death read, ADR 0471; a most, not a
-- sum, so one missing slot reads as one however many ways and phases met it), unloaded (the
-- most remembered arrivals a plan's acts load that any judged phase could not stand, sight's
-- M.standLoads, #849: their death is not read; a most, as unjoined), area_positional
-- and area_truncated (the CHAI_AT commands, #727, and the walks the budget cut short in the Misc
-- scripts the plans' waits ran, which the judged phase did not play: M.areaWake), floored (the ways of the plan's
-- uncertain kills left unsplit below that floor of the plan, ADR 0415), look = { decisions, triggered,
-- remembered (read for a unit the retry remembers losing, Timeline.lossesFrom), remembered_calls
-- (that read's calls, on their own attempt budget), extended,
-- skipped_budget, calls, cpu_s, wear, wear_cpu_s, wear_skipped } (the lookahead's and the wear's;
-- absent when no unit can act) }.
-- opts.at = {} (optional; botrun's): written as the call goes, { stage ("propose", "search",
-- "judge <kind>", "lookahead"), judged (the plans judged so far), phases }: what a decision
-- cut short by its frame budget was doing (botrun's M.DECISION_FRAMES).
-- opts.budget = { decision, attempt, wear } (optional): the lookahead calls this decision may
-- spend, and the wear's calls left this attempt.
-- opts.seen = unit slot -> charId, every red a board showed out of fog this attempt (optional,
-- botrun's): the fog read prices the reds not among these (Bot.fogRead); without it, the
-- reds out of sight.
-- opts.rest = the act keys (M.key) of the plan in hand not yet played (optional; botrun's on a
-- replan): judged as one more plan, kind "rest", its acts as this board still offers them.
-- opts.diag = "deep" (a diagnostic replay's, FR-019): every decision's finalists meet the
-- lookahead's second phase, no trigger or budget asked. A forced plan is botrun's (its acts
-- may be ones no candidate offered: M.unkey reads its keys); "full_info" is sight.fullInfo
-- around the call, with opts.offer = { cands, ctx } (Bot.candidates on the fogged board, read
-- before it): the acts the fogged game allows, judged with every enemy seen.
-- Planner.surprise(plan, k, before, after, legal)
-- -> why the board after its k-th act calls for a new plan, or nil to play act k + 1. legal
-- (optional) = sight.legal: the game no longer offering the next act ends the plan.

local M = {}

-- goals.lua, beside this file: the goals still open and their chance from a board
local Goals = dofile((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "goals.lua")
-- board.lua, as bot.lua loads it: Board.endTile, where an act leaves its unit (a Canto move)
local Board = dofile(PLAYTEST_DIR and (PLAYTEST_DIR .. "/board.lua")
    or ((debug.getinfo(1, "S").source:match("^@(.*/)") or "./") .. "board.lua"))
local endTile = Board.endTile

M.BEAM = 6         -- partial plans kept at each depth
M.PER_UNIT = 4     -- a unit's best acts, by their own score, that the beam tries (and its
                   -- hold and retreat, always: the way out survives the cut)
M.FINAL = 4        -- complete plans judged against the enemy phase
M.SUMMON_PLANS = 2  -- Summons a Summoner's plans are built on, judged beside the beam's
M.MEND_ROUNDS = 3  -- the mend's rounds; past the first, only while no plan is under the cap
                   -- or the best still forfeits a theft ("stolen:<id>", ADR 0475) or our
                   -- counter may fell a recruit in it (ADR 0487)
M.MIRROR_ROUNDS = 3  -- a mirror's builds; past the first, only while one shows a new taker
-- the uncertain kills the judge plays both ways (2^n enemy phases), so a protected unit's death
-- chance is a sum over the ways the phase can go, never read off an average that keeps a
-- likely kill gone (FR-009). Even an enemy that reaches no one is played both ways: its death
-- can free a tile for one that does (test_planner_plays_an_uncertain_kill_both_ways). This
-- many at most, so a board of uncertain kills cannot cost thousands of phases a plan: past
-- it, the most uncertain are branched and the plan records how many it left to the likeliest way
-- (`averaged`). ADR 0384 has the cost.
M.BRANCH = 8
M.AUDIT_WAYS = 4  -- the judged phase's ways whose chances a plan's audit record keeps
M.BOSS_WORTH = 5   -- damage on a Defeat Boss map's boss, per point, against any other's

-- On a Seize map, the enemy standing on the seize tile (sight.objective.tile): the game offers
-- the Seize to no one while it holds the tile, so its death is the win's one step, as a Defeat
-- Boss map's boss's is (vanilla I_14, campaign 4006's Ephraim lap, 2026-11-15: Vigarde, charId
-- 0x6B, on the throne; twelve attempts never struck him together and stalled). The assault
-- strikes it; its HP is weighed as any enemy's (BOSS_WORTH stays the Defeat Boss map's). Its
-- id, or nil. Pure.
function M.throne(objective, enemies)
    local tile = objective and objective.kind == "seize" and objective.tile
    if not tile then return nil end
    for _, e in ipairs(enemies) do
        if e.x == tile.x and e.y == tile.y then return e.id end
    end
    return nil
end

-- death: one unit's death; taken: per HP short at the phase's end; dealt: per HP; kill: per
-- enemy removed; heal: per HP restored; breach: a door opened or the convoy's key taken (a
-- wall strike is worth its turns, #655); win: the game lost, for a unit
-- whose death ends it (a lord's); exp: per experience point our unit's attack teaches it, the
-- game's own count (a full level is 100: about one kill), so the blow that trains the unit
-- that needs it most ranks first among blows of the same risk and progress; gold: points per gold
-- a goal is worth (goals.lua: under careful no item outweighs a life, under bold a good one
-- does). What each further turn to a goal leaves of its chance is goals.lua's GAMMA.
-- Ground toward a goal, a Visit, a Talk recruit and the win itself: the goals' term (goalTerm
-- below), the change a plan makes to each open goal's worth x chance. The win completes every
-- unit's way to the objective (one death's worth in all) and closes every other goal: a later
-- win is the same win, so it waits while what it would close is worth more than the waiting.
M.WEIGHTS = {
    careful = { death = 1000, taken = 2, dealt = 1, kill = 30, heal = 1.5, breach = 25,
                win = 100000, gold = 0.04, exp = 0.3 },
    even = { death = 300, taken = 1, dealt = 1, kill = 30, heal = 1, breach = 25,
             win = 100000, gold = 0.08, exp = 0.3 },
    bold = { death = 60, taken = 0.5, dealt = 1, kill = 40, heal = 0.5, breach = 25,
             win = 100000, gold = 0.15, exp = 0.3 },
}

-- The trainees' experience (army growth; prep.lua Bot.trainees chooses them, campaign.lua puts
-- them on style.trainees): a blow (or a heal) by a trainee earns W.exp again per point it teaches, on top
-- of the W.exp every unit's blow earns, so of two blows equally safe and equally forward the
-- trainee's ranks first and the strong units (a lord, a promoted unit: the game already teaches
-- them less) soften for it (docs/research 0010). Its
-- bound: a blow teaches at most 100 (a level), so the credit is at most W.exp * 100 = 30, below
-- every style's death (60 at the least), and it sits in `value`, which ranks after the cap, the
-- forfeits and the progress (ADMITTED): it never buys a goal, a turn or a risk over the cap.
M.TRAINEE_EXP = 1

-- A skirmish has no goal but the rout, which every plan nears alike, so its whole point is the
-- trainees' experience: in a skirmish style (style.skirmish, campaign.lua's skirmish) the
-- credit also counts as progress, SKIRMISH_TRAINEE_TURNS turns per level (100) the plan
-- teaches its trainees (less what a strong unit's kills take from them, M.traineeCredit), so a
-- trainee's kill outranks a strong unit's of about equal progress (a 40-point kill is 1.2 turns). Progress ranks after the cap, the forfeits and the win, so it
-- never buys a risk over the cap nor delays a rout the plan completes. In a story chapter it is
-- 0: there the credit stays in `value`, after the progress. Pure.
M.SKIRMISH_TRAINEE_TURNS = 3
function M.skirmishProgress(W, style, trained)
    if not (style and style.skirmish) or not trained or trained == 0 then return 0 end
    return M.SKIRMISH_TRAINEE_TURNS * trained / (W.exp * M.TRAINEE_EXP * 100)
end

local traineeSets = setmetatable({}, { __mode = "k" })
-- style.trainees' ids as a set (nil: no trainees), built once per trainees table
local function traineeSet(style)
    local t = style and style.trainees
    if not t or not t.ids then return nil end
    local set = traineeSets[t]
    if not set then
        set = {}
        for _, id in ipairs(t.ids) do set[id] = true end
        traineeSets[t] = set
    end
    return set
end

-- The credit for `charId`'s blow teaching `exp` (0 for a unit that is no trainee). In a
-- skirmish a non-trainee's kill (`kill`: its chance) is charged what it takes from the trainees:
-- `forgone`, the experience a fielded trainee would have earned killing the same enemy (the
-- planner's st.forgoneOf), else the striker's own `exp`. The band's experience is all the
-- skirmish is for, and a kill a strong unit takes is experience no trainee gets (run trs6: two
-- escorts took 16 of 21 kills, most on their own phase while trainees waited). Charging the
-- striker's own experience priced a promoted unit's kill at almost nothing (run tr764: Seth's
-- 2 experience a kill, 25 kills a skirmish, the trainees 1 to 2). Its chip is not charged: it
-- softens for a trainee to finish. Pure.
function M.traineeCredit(W, style, charId, exp, kill, forgone)
    local set = traineeSet(style)
    if not set then return 0 end
    if set[charId] then return exp > 0 and W.exp * M.TRAINEE_EXP * exp or 0 end
    if style.skirmish and kill and kill > 0 then
        local taken = forgone or exp
        if taken > 0 then return -W.exp * M.TRAINEE_EXP * taken * kill end
    end
    return 0
end

-- The most predicted death chance a style accepts for any protected unit in a plan (ADR 0384,
-- FR-010): fixed, never drawn, so a pinned run reproduces exactly. A plan over it never
-- outranks one under it, whatever it gains: a weight can be outbid, a cap cannot.
M.CAPS = { careful = 0.01, even = 0.05, bold = 0.15 }

-- A trainee's cap in a skirmish (style.skirmish): a death there is reloaded (campaign.lua's
-- skirmish), so it costs a retry, not the unit. The cap is still a bound: each try is about a
-- minute of CPU and a band gets SKIRMISH_TRIES of them, so it is the even style's 5%, not the
-- bold 15%. Over ten risky phases 5% each still finishes a try clean 60% of the time, and two
-- tries 84% (at 15%, 20% and 36%). Under the careful 1% an L1-2 trainee next to a monster is
-- refused almost every attack (run trs7: trainees struck 6 times in a 10-turn skirmish).
M.SKIRMISH_TRAINEE_CAP = 0.05
-- The cap `charId` is admitted at: the style's, or a trainee's in a skirmish if higher. Pure.
function M.unitCap(style, cap, charId)
    if style and style.skirmish then
        local set = traineeSet(style)
        if set and set[charId] then return math.max(cap, M.SKIRMISH_TRAINEE_CAP) end
    end
    return cap
end
-- The style's cap (M.CAPS), raising on a style with none.
function M.styleCap(style)
    return M.CAPS[style.aggression]
        or error("planner.lua: no risk cap for style " .. tostring(style.aggression))
end
-- The cap `charId` is admitted at under `style`: the one owner the planner's admission and
-- Bot's closer read (capFor) both ask.
function M.capOf(style, charId) return M.unitCap(style, M.styleCap(style), charId) end

-- Whether death chance `d` is within `cap`: a sum of branch products can land a few ulps over a
-- chance that is at the cap, and that is not an excess.
M.DUST = Goals.DUST
-- the chance at which a kill or a win counts as done: `score` counts a target gone at a kill of
-- this much, the judge a composed kill, the assault a lone strike's, and the rank a plan's win
-- (M.outranks). One line, so what the planner calls "gone" and what it ranks as "won" agree
M.GONE = 0.5
-- the chance at which a win, a kill or a counter's kill counts as advancing the level under the
-- idle rule (ADR 0439, #744): a bait with a 0.0003 win chance is no bait. Ch21's all-wait plan
-- with one unit in reach read as "baiting" and outranked every under-cap march, and cost charId 2
-- a 0.93 death three times. Nicolas's call (2026-11-23): 0.05, the value replayed; the caps run
-- 0.01 to 0.15. A weight, his to move.
M.ADVANCE_MIN = 0.05
-- the lookahead's budget (FR-018): extra judged calls (sight.nextPhase, one a finalist) per
-- decision and per attempt. 128 an attempt, not 32: 32 ran out before the boss fight on
-- Manchego Stars ch03 and two vanilla starts, so the decisive turns were judged one phase deep
-- (#570)
M.LOOK_DECISION = 8
M.LOOK_ATTEMPT = 128
-- the wear (ADR 0421, 0495): the most enemy phases a unit's HP is carried over while the
-- army cannot heal it back. 3, the least that read Colm's Ch9 death (27 HP outlives two hits of
-- 12: runs wg2x23 and wg3x23, #510). Its own budget of sight.nextPhase calls, beside the
-- lookahead's: a decision and an attempt, set so it cuts no game. The most seen were 57 and 122
-- (vanilla Ch11, lap3e/11, run wn11); once a unit whose Vulnerary falls short is read too (ADR
-- 0495), vanilla Ch21 s4007 a1 spent 256 by turn 21 of 41 (run w495b), so the attempt's is 512
-- (about 0.11 CPU s a call)
M.WEAR = 3
M.WEAR_DECISION = 64
M.WEAR_ATTEMPT = 512
-- Whether a plan's `took` ids hold a goal (a visit, chest or talk). A convoy use is no goal: the
-- plan only moves an item. Pure.
function M.tookGoal(took)
    for id in pairs(took) do
        if id:sub(1, 7) ~= "convoy:" then return true end
    end
    return false
end
function M.admits(d, cap) return d <= cap + M.DUST end

-- Whether complete plan rank `a` ranks before `b` (ADR 0384, FR-011 to FR-013). Admission
-- first: stage 1 reads the next enemy phase and the wear, stage 2 (where no plan passes
-- stage 1) the next phase alone, neither the lookahead's second phase but for a unit a retry
-- remembers losing (ADR 0470, 0514, 0515, 0517). Over the cap, the
-- smaller chance of a game over first: a lord's death is no risk among others, it ends the
-- chapter (Nicolas, 2026-11-01); then, once the bot's own stall reading has fired (opts.idle,
-- ADR 0439), a plan that advances the level before an idle one (`idle`: a hold, or a march over
-- the cap; an under-cap march is not idle, ADR 0458); then, among the plans within one cap of
-- the least first excess (`over_band`, M.rebase: the death chance the style accepts for any
-- gain, so a plan that keeps a goal for no more than that over the safest is the trade the
-- style makes under the cap), fewer goals forfeited (ADR 0520: vanilla Ch9 s4003, T3, a plan
-- 0.01 over that forfeits the village and none within a cap that keeps it, 0.93 over: the
-- village goes, the 0.93 is never bought); then the smallest largest excess, then
-- summed excess, then largest death chance. Each of those is read on the next enemy
-- phase first (`first_*`) and on both phases only to break its ties: the lookahead's second
-- phase has our units stand still another round, and over Manchego Stars ch03's pilots its readings
-- came true 0 of 8 times where the next phase's were about right, so ranking by both let a
-- unit be sent to an 82% death to dodge another's second-phase 90% (ADR 0389, amended
-- 2026-11-08; careful seed 3010 turn 18, replayed). Then the admitted order: fewer goals forfeited
-- (the completion ledger's), the likelier win (only one likelier than not: M.GONE), more
-- progress. Allied greens' summed death chance breaks ties among the plans within a turn of
-- the most progress judged (FR-012: only there, and never ahead of a forfeit or the win): `behind`, the whole turns a plan's progress
-- is short of the best's, comes first, then the greens. Measured from the best rather than
-- between each two plans, it is an order a sort can keep: "within a turn of each other" is
-- not one (0, 0.8 and 1.6 would each tie their neighbour). `behind` is set by M.plan once
-- every plan is judged (M.rebase). Then the progress itself, then `value`, the judged score:
-- what a plan deals, kills, heals and loses in HP (Nicolas, 2026-11-02: without it a unit
-- within the cap never chips an enemy it cannot kill this turn, as the counter's HP is all
-- the rank would see). The score after the progress, so a unit chips, heals or kills only
-- from as forward a tile as its march: the advisory panel's decision, on Nicolas's
-- instruction (ADR 0384's amendment of 2026-11-02, research record 0024, which has the
-- numbers; why the reverse order lost more units is open, #565). The fog read (Bot.fogRead)
-- is no key of its own: it is in each unit's death, which admission and the over-cap order read
-- (ADR 0529; it ranked here last, after `value`, from #510 PR A until then). Last the largest
-- death chance, the summed one, more
-- HP left, and the acts as a stable key. The wear (`wear`, `wear_unread`) ranks nowhere: it
-- only admits, at the first of admission's two stages (ADR 0517, which put it back there).
local ADMITTED = { { "forfeits", 1 }, { "fell_recruit", 1 }, { "complete", -1 }, { "behind", 1 },
                   { "green_die", 1 }, { "progress", -1 }, { "value", -1 } }
-- Whether readings `near` (goal id -> turns) set a new low against `best` (the army's best so
-- far, same ids; Goals.nearer, botrun's own test): some goal strictly nearer than ever. A goal
-- `best` has no reading for (no way to it on the board the plan starts from) sets none (#698).
function M.setsLow(near, best)
    for id, t in pairs(near) do
        if Goals.nearer(t, best[id]) then return true end
    end
    return false
end

function M.outranks(a, b)
    if a.admitted ~= b.admitted then return a.admitted end
    local order = { { "max_die", 1 }, { "sum_die", 1 }, { "hp_left", -1 },
                    { "key", 1 } }
    local lead = {}
    if not a.admitted then
        lead = { { "first_game_over", 1 }, { "idle", 1 }, { "over_band", 1 }, { "forfeits", 1 },
                 { "first_max_exceed", 1 },
                 { "first_sum_exceed", 1 },
                 { "game_over", 1 }, { "max_exceed", 1 }, { "sum_exceed", 1 }, { "max_die", 1 } }
    end
    for _, o in ipairs(ADMITTED) do lead[#lead + 1] = o end
    for i = #lead, 1, -1 do table.insert(order, 1, lead[i]) end
    -- `behind` says nothing until M.rebase has set it over the plans compared: one rank with it
    -- and one without is a plan compared outside that set
    if (a.behind == nil) ~= (b.behind == nil) then
        error("planner.lua: a rank compared before M.rebase set how far behind it is")
    end
    for _, o in ipairs(order) do
        local x, y = a[o[1]], b[o[1]]
        -- a band no rebase set (a rank compared outside a decision's set) is no band
        if o[1] == "over_band" then x, y = x or 0, y or 0 end
        -- the win ranks first only where it is likelier than not (M.GONE, the line `score` counts
        -- a target gone at). Below it the chance still counts, through `value` (goalTerm's
        -- objective worth and its win term): a 0.09% chance outranked plans worth 340 more in
        -- `value` and cost Ch17 seed 2 its Eirika (#641, ADR 0425)
        if o[1] == "complete" then
            if x < M.GONE then x = 0 end
            if y < M.GONE then y = 0 end
        end
        -- a chance summed in another order differs by float dust, which is no difference
        local differ = x ~= y
        if type(x) == "number" and type(y) == "number" then differ = math.abs(x - y) > M.DUST end
        if differ then
            if o[2] > 0 then return x < y end
            return x > y
        end
    end
    return false
end

-- Sets each rank's `behind` (M.outranks) from the most progress among the ranks `ok` allows
-- (all when nil: a plan that may not be played is no measure), and returns the index of the
-- best of those.
-- Whether plan `best` (a plan state with its rank and `trained`, the trainees' credit in its
-- value) is the pick of `pool` only thanks to the credit: some plan of the pool outranks it once
-- every plan's credit is taken out of its value. Pure.
function M.steered(best, pool)
    local function bare(st)
        local r = {}
        for k, v in pairs(st.rank) do r[k] = v end
        r.value = r.value - (st.trained or 0)
        r.progress = r.progress - (st.trainedProgress or 0)
        return r
    end
    local mine = bare(best)
    for _, st in ipairs(pool) do
        if st ~= best and M.outranks(bare(st), mine) then return true end
    end
    return false
end

-- `cap` (the style's, M.styleCap) also sets each over-cap rank's `over_band` (ADR 0520): the
-- whole caps its first excess (first_max_exceed) is above the anchor, the least first excess
-- among the allowed over-cap ranks of the group M.outranks puts first (the least chance of a
-- game over, then not idle): a plan that ranks behind on those is never the safest the band is
-- read from. Measured from that anchor as `behind` is from the most progress, so it is an
-- order a sort keeps; a rank below it is band 0. The width is the style's cap, not a trainee's
-- own (M.unitCap): the band is a span of death chance, read the same for every unit. Nil or
-- non-positive cap: none (a band an earlier call set is cleared, so every call says the same).
function M.rebase(ranks, ok, cap)
    local top, least, go, idle
    if cap and cap <= 0 then cap = nil end
    for i, r in ipairs(ranks) do
        local allowed = not ok or ok(i)
        if allowed and (not top or r.progress > top) then top = r.progress end
        -- the anchor: the least (game over, idle, first excess) among the allowed over-cap
        -- ranks, in M.outranks' own order of those keys (game over within float dust)
        if cap and allowed and not r.admitted and r.first_max_exceed then
            local g, i2, x = r.first_game_over or 0, r.idle or 0, r.first_max_exceed
            if not least or g < go - M.DUST
                or (math.abs(g - go) <= M.DUST and (i2 < idle or (i2 == idle and x < least))) then
                go, idle, least = g, i2, x
            end
        end
    end
    top = top or 0
    local best
    for _, r in ipairs(ranks) do
        r.behind = math.floor(top - r.progress + M.DUST)
        r.over_band = nil
        if cap and r.first_max_exceed then
            local above = r.first_max_exceed - (least or 0)
            r.over_band = math.max(0, math.floor(above / cap + M.DUST))
        end
    end
    for i, r in ipairs(ranks) do
        if (not ok or ok(i)) and (not best or M.outranks(r, ranks[best])) then best = i end
    end
    return best
end

-- The march record (best.march, botrun's trace `march`): for each unit sent to a goal
-- (`assigned`, the decision's: { u, tile, turns, beside }), why its turns to it did or did not
-- shrink. A chest opener's turns stayed flat for several turns on end (vanilla Ch19, #764) and
-- the trace could not say whether no plan marched it, the rank put the march behind, or no tile
-- of its move set is nearer. One row a unit that can act:
--   id, turns (its turns to the goal now),
--   played (its own progress, turns cut, in the plan played),
--   best = the judged plan that cuts the most of its turns (the better rank on a tie): { own,
--          admitted, max_die, behind (M.rebase's), ahead (how many judged plans outrank it; 0 is
--          the played one), played (it is) },
--   tiles = the most turns cut from any tile of its move set (ctx.moveTiles), nil when the
--           played plan already cut some. `tiles` above `best.own` is a generator gap; `best`
--           above `played` is the rank's choice.
-- No new judged read: each plan's per-unit shares were taken in its own judge (st.ownProgress).
-- The one scan, `tiles`, is a turnsTo per tile of the move set, once per unit the played plan
-- leaves no nearer for ctx.marchFlat[u.id] phases (M.FLAT_SCAN: a unit that waits one phase for
-- a door is no gap; memoised by turnsFor's key; the stalled march is what the row exists for).
-- Written only for a caller that keeps ctx.marchFlat (botrun): other plans skip the record and
-- each plan's own share (st.ownProgress), the cost of one turnsOn read per assigned unit.
M.FLAT_SCAN = 2
function M.marchRecord(assigned, ctx, judged, played, turnsTo, progress)
    local out, mine = {}, {}
    progress(played, mine)
    for _, a in ipairs(assigned) do
        local u = a.u
        local tiles = ctx.moveTiles and ctx.moveTiles(u) or {}
        if #tiles > 0 then
            local bestSt, own
            for _, j in ipairs(judged) do
                local o = j.st.ownProgress and j.st.ownProgress[u.id] or 0
                if not bestSt or o > own + M.DUST
                    or (o > own - M.DUST and M.outranks(j.st.rank, bestSt.rank)) then
                    bestSt, own = j.st, o
                end
            end
            local row = { id = u.id, turns = a.turns, played = mine[u.id] or 0 }
            if bestSt then
                local ahead = 0
                for _, j in ipairs(judged) do
                    if M.outranks(j.st.rank, bestSt.rank) then ahead = ahead + 1 end
                end
                local r = bestSt.rank
                row.best = { own = own, admitted = r.admitted, max_die = r.max_die,
                             behind = r.behind, ahead = ahead, played = bestSt == played or nil }
            end
            if row.played <= M.DUST and ((ctx.marchFlat or {})[u.id] or 0) >= M.FLAT_SCAN then
                local most = 0
                for _, t in ipairs(tiles) do
                    local n = turnsTo(u, a.tile, { x = t.x, y = t.y, acted = true }, a.beside)
                    if n and a.turns - n > most then most = a.turns - n end
                end
                row.tiles = most
            end
            out[#out + 1] = row
        end
    end
    table.sort(out, function(x, y) return x.id < y.id end)
    return out
end

-- `act`'s standing exposure for a unit at `hp`, the enemies in `gone` left out: the chance
-- it dies and the HP it loses if each enemy that reaches its tile strikes it, and the traps
-- due on its end tile this turn (`act.trapBlows`, sight.trapBlows), which the beam must see as
-- the judge does: else every plan that holds off a fire tile is cut for one that marches onto it.
local function exposureRisk(act, hp, gone, odds)
    local strikes = {}
    for _, s in ipairs(act.exposure or {}) do
        if not gone[s.id] then strikes[#strikes + 1] = s.dist end
    end
    for _, b in ipairs(act.trapBlows or {}) do strikes[#strikes + 1] = b end
    if #strikes == 0 then return 0, 0 end
    return odds(strikes, hp)
end

-- the one owner is Board.sortedKeys (board.lua): bot.lua walks sets in the same order
local sortedKeys = Board.sortedKeys
M.sortedKeys = sortedKeys

-- What losing unit `charId` costs: the chapter, for one whose death ends the game (its death
-- sets EVFLAG_GAMEOVER, a lord's: sight.objective.gameOver), else one unit's death.
local function loss(W, st, charId)
    -- a Phantom's death costs nothing (a gSummonConfig summon character): the party never owned it
    if st.phantoms and st.phantoms[charId] then return 0 end
    return st.gameOver[charId] and W.win or W.death
end

-- Whether a green's death is paid in a plan's value (#788, ADR 0482): when it spoils the clean
-- clear, i.e. it ends the game (an escort, paid W.win), it is an owed recruit (ADR 0381: vanilla
-- Ch2's Ross), or the chapter's ending tests its life (`gated`, botrun's api.gated: a reward it
-- may gate). `gated` nil (unread) pays every green, ADR 0376's rule. Any other green's death
-- costs nothing, in the value or the rank's green_die tie-break (ADR 0384): its death is still
-- predicted, and reported.
function M.greenPaid(st, g, gated)
    return gated == nil or st.gameOver[g.charId] or st.recruits[g.id] or st.loose[g.id]
        or gated[g.charId] or false
end

-- The ledger goal an act takes (Goals' ids): a Talk its recruit, a Visit or a chest its tile;
-- nil for any other act.
local function takes(act)
    if act.act == "talk" then return "recruit:" .. act.targetId end
    if act.act == "visit" or act.act == "chest" then
        return act.act .. ":" .. act.move.x .. "," .. act.move.y
    end
    return nil
end

-- The experience an exchange teaches our unit, over its ways (`ways`: exchangeOf's joint,
-- { p, dealt, back }): `x` is the game's count for our blows dealing nothing, dealing damage and
-- killing (sight.lua expOf), `hp` the HP the other side is at, `unitHp` our unit's. A way that kills
-- our unit teaches nothing (GetBattleUnitExpGain: its HP is 0). `struck`: the exchange is an
-- enemy's strike on our unit, so our blows are its `back` (our counter) and its `dealt` is
-- what we lose; else it is our attack, the other way round. ADR 0414.
local function taught(x, ways, hp, unitHp, struck)
    if not x then return 0 end
    local sum = 0
    for _, w in ipairs(ways or {}) do
        local ours, lost = w.dealt, w.back
        if struck then ours, lost = w.back, w.dealt end
        if lost < unitHp then
            sum = sum + w.p * (ours >= hp and x.kill or ours > 0 and x.hit or x.none)
        end
    end
    return sum
end

-- The HP `e` stands on once its own phase begins, after the plan leaves it on `hp` and the tile
-- gives it `heal` HP (sight.terrainHeal, via the plan's memo `st.healOf`): the game heals a unit
-- on a heal tile at the start of its faction's phase, before any enemy acts
-- (MakeTerrainHealTargetList, bmtarget.c:587-608; AddUnitHp holds it to max HP). The enemy
-- stands on its tile through our phase, so its tile now is the one that heals it (#709). No heal
-- leaves `hp` as it is; the cap is the unit's max HP (GetUnitMaxHp, bot.lua's context) and never
-- below the HP it stands on now, so a unit over its max is not credited a wound by the clamp. A
-- unit left at 0 HP gains nothing. `hp` here is ONE HP (a survivor's): `survivorDealt` is the
-- one owner of the survivors' share of an expectation that mixes a kill.
function M.healed(heal, e, hp)
    if heal == 0 or hp <= 0 then return hp end
    return Board.addHp(hp, heal, math.max(e.maxhp or hp, e.hp))
end

-- The surviving branch's mean damage of `dealt` on `hp`, a mean over the kill branch too (a kill
-- deals the HP it had), given its chance `kill` < 1; held to [0, hp]: a survivor was left above 0,
-- so more than hp is a rounding of `dealt`, never a bigger wound. The one read of it, for the
-- heal (M.outlasting) and the idle rule's wound (advances(), #744).
function M.survivorDealt(hp, dealt, kill)
    return math.min(hp, math.max(0, (dealt - kill * hp) / (1 - kill)))
end

-- What a blow of `dealt` on `hp` earns once the heal is counted (`kill`: its chance to kill). The
-- kill branch earns what it always did (the dead heal nothing: `dealt` there is the HP it had),
-- the surviving branch only the wound that outlasts the heal, healed(hp) - healed(hp - its mean
-- damage); the whole `dealt` where nothing heals.
function M.outlasting(heal, e, hp, dealt, kill)
    kill = kill or 0
    if heal == 0 or kill >= 1 or hp - dealt <= 0 then return dealt end
    if kill == 0 then return M.healed(heal, e, hp) - M.healed(heal, e, hp - dealt) end
    local survived = M.survivorDealt(hp, dealt, kill)
    return kill * hp + (1 - kill) * (M.healed(heal, e, hp) - M.healed(heal, e, hp - survived))
end

-- An act's own score, given the partial plan `st` before it (enemy HP already taken, enemies
-- already counted gone). Returns the score and the act's effects on the plan.
local function score(act, st, W, style, reads)
    local odds, likeliest, counterAt = reads.odds, reads.likeliest, reads.counterAt
    -- the HP the plan has left its unit so far: a heal earlier in the plan stays (from the start
    -- board's, a staff heal before its target's wait was undone; ADR 0408). An attack's own HP
    -- is set below, on the HP it fought at (the counter's ways add the plan's heals back)
    local fx = { hp = st.hp[act.unitId] or act.unitHp, gone = nil, enemyHp = nil }
    local v = 0
    if act.act == "attack" and act.f then
        local f, e = act.f, act.targetUnit
        -- the game played the exchange at the target's own HP; at the lower HP an earlier act
        -- of the plan leaves it, its damage is read capped there (the plan's HP is an average:
        -- design decision 5)
        local hp = st.enemyHp[e.id] or e.hp
        local kill, dealt = odds({ f.dealt }, hp)
        -- an owed unit no one may Talk yet keeps every credit of a red; only its death is priced
        if st.loose[e.id] then fx.recruitHit = { id = e.id, p = kill } end
        if st.recruits[e.id] then
            -- a recruit is talked over, not worn down: its damage earns nothing, and its death
            -- is its goal lost (the goals' term reads fx.recruitHit)
            fx.recruitHit = { id = e.id, p = kill }
            -- its goal is one unit (W.death); what its death costs beyond that (the chapter,
            -- when it ends the game: loss())
            v = v - (loss(W, st, e.charId) - W.death) * kill
        else
            -- the objective's boss: every point of its HP is a step to the win, as far as the
            -- win is wanted now (st.bossWant: 1 with nothing else left to get, near 0 with a
            -- rich goal open -- vanilla Ch5 attempt 8: a chip on the boss, credited five times,
            -- crit it dead with three villages open)
            local want = st.bossWant or 1
            local winning = st.objective == "boss" and M.isWinBoss(e, st.winBoss)
            local target = winning and 1 + (M.BOSS_WORTH - 1) * want or 1
            local worth = (e.isBoss and 1 + 4 * want or 1) + (act.first and 1 or 0)
            -- only the wound that outlasts the tile's heal: a fort heals it back at the start
            -- of the enemy's phase (#709, M.outlasting); the plan's own HP is the unhealed one
            local earned = M.outlasting(st.healOf(e), e, hp, dealt, kill)
            -- at the HP the plan leaves the target: a kill an earlier blow of the plan set up is
            -- this unit's, so the plan's chip and finish train the finisher
            local exp = taught(f.exp, f.joint, hp, act.unitHp)
            fx.trained = M.traineeCredit(W, style, act.unit, exp, kill,
                                         st.forgoneOf and st.forgoneOf(e))
            v = v + W.dealt * earned * target + W.kill * kill * worth + W.exp * exp + fx.trained
        end
        if f.counters then
            -- the counter's risk is its chance to kill (a target dead before it answers takes
            -- nothing: the game's play of the exchange); the HP it takes, its likeliest loss, is
            -- paid once, at the end, after any heal the plan gives back (the judge's deficit)
            -- The counter at the HP the plan's earlier blows leave the target, over their ways
            -- (sight.counterAt, off the exchange's own pairs; #764 R8 item 3): a striker seated
            -- after a heavy blow is not charged the full-HP boss's answer. The game's spread
            -- where no pairs were given, or no blow came first.
            local back = f.counterDist
            if f.joint and st.kill[e.id] then
                back = counterAt(f.joint, st.kill[e.id], e.hp)
            end
            local die = odds({ back }, act.unitHp)
            fx.die = die
            v = v - loss(W, st, act.unit) * die
            -- the HP the board is left at: the likeliest the counter leaves it alive at (ADR
            -- 0463), never the mean, an HP the game cannot produce. A heal after it is worth only
            -- what that HP lacks: none for a counter that most likely misses
            fx.hp = likeliest({ back }, act.unitHp)
            -- the judge chains it with the enemy phase's strikes, so a counter that lands is
            -- not averaged away
            fx.counter = { back }
            -- the exchange's pairs (what it deals, what its counter takes) as the game plays
            -- them, for the judge to play the enemy phase on the HP each pair leaves (T100b)
            if f.joint then fx.exchange = { target = e.id, joint = f.joint } end
        end
        fx.enemyHp = { id = e.id, hp = hp - dealt }
        -- the weapon uses the exchange spends at the HP the plan leaves the target (#644
        -- review): a blow its sooner death cuts off spends none. The attacker's, for the judged
        -- phase to arm it with, and the counter's off the enemy's weapon (its slot as the
        -- board's)
        fx.wear = { slot = f.wearSlot, uses = M.wearAt(f.wearAt, hp) }
        if f.counterSlot then
            fx.redWear = { id = e.id, slot = f.counterSlot, uses = M.wearAt(f.counterWearAt, hp) }
        end
        -- what the blow does, for the judge to play the kill both ways (its odds composed with
        -- the plan's other blows on the target, at the target's own HP)
        fx.kill = { id = e.id, dist = f.dealt }
        if kill >= M.GONE then
            fx.gone = e.id
            -- a looter's fall gives its chest's item back (bmmind.c): its loot goal is taken
            -- (st.loots: Goals' loot goals by the looter's id, #767)
            fx.took = st.loots and st.loots[e.id]
        end
        -- the boss's death is the win: its worth is the goals' (goalTerm), what it completes
        -- less what it closes, never a sum of its own, or no goal could ever wait for it
        if st.objective == "boss" and M.isWinBoss(e, st.winBoss) then fx.win = kill end
    elseif act.act == "talk" then
        -- the recruit joins us: it is off the enemy side, for the plan's later acts and for the
        -- judged phase, as a kill is; its goal is taken (the goals' term)
        fx.gone = act.targetId
        fx.took = takes(act)
    elseif act.act == "dance" then
        -- the ally is refreshed (bmmind.c ActionDance clears its US_UNSELECTABLE and HAS_MOVED):
        -- it may act again, which its second act's own score pays. The Dance is worth nothing
        -- on its own, and the game offers it only on an ally that has acted (extend)
        fx.refresh = act.targetId
    elseif act.act == "summon" then
        -- the Phantom stands on act.summonAt (mapanim_summon.c). The act is worth nothing of its
        -- own: what the Phantom draws away from our units is the judged phase's to read, the
        -- enemy phase played with it standing there (fx.summon -> st.summons)
        fx.summon = { id = act.unitId, x = act.summonAt.x, y = act.summonAt.y }
    elseif act.act == "rescue" then
        -- the target is carried (bmunit.c UnitRescue): off the map, never the AI's target, and
        -- dropped alive if its carrier dies (DropRescueOnDeath). What that saves it is the
        -- judged phase's to read; a carried recruit's Talk waits on a Drop (goalTerm)
        fx.carry = { id = act.targetId, by = act.unitId }
    elseif act.act == "drop" then
        -- the carried unit is set down on act.dropAt (bmunit.c UnitDrop)
        fx.drop = { id = act.targetId, x = act.dropAt.x, y = act.dropAt.y }
    elseif act.act == "visit" or act.act == "chest" then
        -- the goal is taken; what it is worth against the risk there is the goals' term
        -- against the unit's exposure, by style
        fx.took = takes(act)
    elseif act.act == "staff" and act.amount then
        -- a planned heal: what the target is short by now in the plan, up to the staff's amount.
        -- This is AddUnitHp's clamp to GetUnitMaxHp (sight.maxHps), applied here because the HP
        -- is the plan's, which no game state holds
        local t = act.targetUnit
        local hp = st.hp[t.id] or t.hp
        -- the staff's amount the clamp leaves: what the target is short by, up to the amount
        local gain = Board.addHp(hp, act.amount, t.maxhp or hp) - hp
        -- and the experience the staff teaches the healer (the game's count, sight.staffExp)
        -- (a trainee healer's staff experience is credited as a trainee's blow is: the guides'
        -- healers level by the staff, docs/research 0010)
        local exp = gain > 0 and (act.exp or 0) or 0
        fx.trained = M.traineeCredit(W, style, act.unit, exp)
        v = v + W.heal * gain + W.exp * exp + fx.trained
        fx.heals = { id = t.id, hp = hp + gain }
        -- the game offers Staff only on someone hurt: a heal before the blow is no act
        fx.blocked = gain <= 0
    elseif act.act == "item" and act.amount then
        -- a Vulnerary on the unit itself: what it is short by now in the plan (a heal earlier
        -- in it counts). FE8 refuses one at full HP (CanUnitUseHealItem), so then it is no act.
        -- The HP it would restore past max is thrown away with a use, and costs what a restored
        -- HP earns: it is offered at any HP below max (bot.lua mends), and a use spent for a
        -- point or two is a use gone (ADR 0408 has the break-even). What it can throw away is
        -- counted up to the unit's max HP, the most it could ever restore it (ADR 0491): an
        -- Elixir's 99 on a 36-HP lord is a full heal, so its waste is the HP the lord still
        -- has, and it beats a Vulnerary once that is less than what the Vulnerary leaves short
        local hp = st.hp[act.unitId] or act.unitHp
        local gain = math.min(act.amount, act.unitMaxHp - hp)
        local most = math.min(act.amount, act.unitMaxHp)
        v = v + W.heal * (gain - (most - math.max(gain, 0)))
        fx.hp = hp + gain
        fx.heals = { id = act.unitId, hp = hp + gain }
        fx.blocked = gain <= 0
    elseif act.act == "staff" or act.act == "item" then
        v = v + W.heal * (act.gain or 0)
    elseif act.obstacle and act.obstacle.blow then
        -- a wall takes what the game's forecast of the strike deals (sight.strikeWall); one
        -- the plan has already broken is no act -- a second strike planned on it was a crash
        -- its HP is its trap's (`at`, bot.lua wallKey: a two-tile wall's tiles share one; the
        -- tile struck on an act built without one), and its fall opens the tile struck
        local tile = act.obstacle.x .. "," .. act.obstacle.y
        local at = act.obstacle.at or tile
        local hp = st.walls[at] or act.obstacle.hp
        -- no flat `breach` worth (#655, Nicolas 2026-11-18): the HP it takes off is worth the
        -- turns it takes off every way through the wall (the goals' read, turnsOn); a flat
        -- reward on top counted the same thing twice
        fx.wall = { at = at, hp = hp - act.obstacle.blow.dealt }
        -- the uses the strike spends (#644 review): every blow on a wall lands, and a blow
        -- thrown once the wall is broken is never thrown, at the HP the plan leaves the wall
        -- (the forecast was played at its own: sight.strikeWall's wearAt)
        fx.wear = { slot = act.obstacle.blow.wearSlot, uses = M.wearAt(act.obstacle.blow.wearAt, hp) }
        fx.blocked = hp <= 0
        if fx.wall.hp <= 0 then fx.opened = tile end
    elseif act.act == "supply" then
        -- the convoy's door key taken when no one fielded can open the door on the way
        -- (bot.lua supplyKey): the act that opens the way, as a door's opening or a wall's
        -- strike is. The convoy holds that one key: a second Take of it in the plan is no act
        v = v + W.breach
        fx.took = "convoy:" .. act.item .. "x" .. act.uses
        fx.blocked = st.took[fx.took] == true
    elseif act.act == "trade" then
        -- a teammate's key handed over by Trade (bot.lua trades, #688): the act that opens the
        -- way, as the convoy's Take is. The holder holds that one key: a second Trade of it in
        -- the plan is no act. A hand-off out of a thief's reach (act.handoff, ADR 0483) opens
        -- no way: what it is worth is the theft the judged phase no longer plays
        if not act.handoff then v = v + W.breach end
        local holder, taker = M.tradeEnds(act)
        fx.took = "trade:" .. holder .. ":" .. act.item .. "x" .. act.uses
        -- a full-bag taker's give-back (`back`) leaves its bag the same way: a second Trade
        -- that names that item, from the taker, is no act either (two hand-offs to one full
        -- teammate named its one give-back twice, and the judged phase could not stage both)
        if act.back then
            fx.tookBack = "trade:" .. taker .. ":"
                .. act.back.id .. "x" .. act.back.uses
        end
        fx.blocked = st.took[fx.took] == true or (fx.tookBack ~= nil and st.took[fx.tookBack] == true)
    elseif act.obstacle or act.act == "door" then
        -- a door keeps `breach` (#658). So does a wall strike with no forecast of its blow: the
        -- goals then cost the wall by the walk alone (bot.lua strikersOf), so the turns can
        -- never price it, and only the unit whose own way it is was offered it (breach)
        v = v + W.breach
        if act.door then fx.opened = act.door.x .. "," .. act.door.y end
    elseif act.act == "seize" then
        fx.win = 1   -- the win, scored as the boss's death is (goalTerm)
    end
    return v, fx
end

-- one act's worth and effects on plan state `st` (the tests read a Trade's `took`, ADR 0483)
M.score = score

local function key(act)
    -- a Take's target is the lock its key is for ("lock" .. terrain, #699): a chest's Take told
    -- from a door's (no terrain), so a replay takes the chest key the plan took
    local k = string.format("%d>%s@%d,%d>%s", act.unitId, act.act, act.move.x, act.move.y,
        tostring(act.targetId or (act.obstacle and (act.obstacle.x .. "," .. act.obstacle.y))
                 or (act.terrain and "lock" .. tostring(act.terrain))))
    -- a Drop is told apart by where it sets the unit down, a Canto move by where it ends
    local at = act.dropAt or act.summonAt
    if at then k = k .. "/" .. at.x .. "," .. at.y end
    if act.canto then k = k .. "~" .. act.canto.x .. "," .. act.canto.y end
    -- the same strike with another of the unit's weapons (#642): its slot
    if act.slotKey then k = k .. "#" .. tostring(act.slot) end
    -- a refreshed unit's second act (a Dance): told apart from the first it made the same way
    if act.again then k = k .. "^" end
    return k
end

-- a plan's acts as keys, in order: what tells two plans apart
local function keysOf(st)
    local out = {}
    for _, x in ipairs(st.acts) do out[#out + 1] = key(x) end
    return out
end
-- a plan's identity as one string: the dedupe's and the rank's stable key
local function planKey(st) return table.concat(keysOf(st), " ") end

-- Whether plan `a` is plan `b` but for one unit's wait tile: the same acts in the same order,
-- the one difference a wait of one unit at another tile, the plans' death chances the same
-- (rank.max_die, rank.sum_die: the owners), and both tiles `calm` (in no red's reach, so neither
-- blocks a way nor draws a strike in the enemy phase the judge plays: the model's equal odds are
-- then the game's). A tile that may block or draw is what the judge is there to read. Pure.
local function waitCopy(a, b, calm)
    if #a.acts ~= #b.acts then return false end
    local diff, at
    for i, x in ipairs(a.acts) do
        local y = b.acts[i]
        if key(x) ~= key(y) then
            if x.act ~= "wait" or y.act ~= "wait" or x.unitId ~= y.unitId
                or (diff and diff ~= x.unitId) then return false end
            diff, at = x.unitId, { x.move, y.move }
        end
    end
    if not diff then return false end
    if math.abs(a.rank.max_die - b.rank.max_die) > M.DUST
        or math.abs(a.rank.sum_die - b.rank.sum_die) > M.DUST then return false end
    return calm(at[1].x, at[1].y) and calm(at[2].x, at[2].y)
end
-- calm(x, y) for M.finalists: a tile is calm when no red we know of reaches it (a lazily read
-- set: sight.threat over ctx.enemies and ctx.threats), nor may an unseen one the fog read
-- prices (`fog`, Bot.fogRead's: its own reach read, ADR 0529). No sight.threat: none is calm.
function M.calmOf(sight, ctx, fog)
    local reaches
    return function(x, y)
        if not sight.threat or (fog and fog.reaches(x, y)) then return false end
        if not reaches then
            reaches = {}
            for _, l in ipairs({ ctx.enemies, ctx.threats }) do
                for _, e in ipairs(l) do reaches[#reaches + 1] = sight.threat(e) end
            end
        end
        for _, r in ipairs(reaches) do
            if r(x, y) > 0 then return false end
        end
        return true
    end
end
-- The finalists (ADR 0530): the best `n` of `sts` (the complete plans judged, in rank order)
-- that tell the judge something. A plan that is a finalist's copy but for one unit's wait tile
-- (waitCopy; `calm(x, y)`: no red reaches the tile) is passed over, so the slots reach a plan
-- that differs. `keep`, the rank's own pick, is always a finalist, and no plan that is its copy
-- stands beside it. Where no plan is admitted (the fallback), the plan with the least summed
-- death chance is a finalist too, if no finalist has it. Either one, when the slots are full,
-- takes the place of the lowest-ranked finalist that is not the other: the plan the rank trusts
-- least. Never more than `n`. Only the playout judge picks so: the lookahead's second phase has
-- our units stand still, so a wait tile does tell its plans apart. Pure.
-- -> the finalists, and the plans left over, in rank order
function M.finalists(sts, n, calm, keep)
    local out = {}
    local function copyOf(st, l)
        for _, f in ipairs(l) do
            if waitCopy(st, f, calm) then return true end
        end
        return false
    end
    for _, st in ipairs(sts) do
        if #out >= n then break end
        if st == keep or not (copyOf(st, out) or (keep and waitCopy(st, keep, calm))) then
            out[#out + 1] = st
        end
    end
    local function put(st, held)
        for _, f in ipairs(out) do
            if f == st then return end
        end
        if #out < n then out[#out + 1] = st return end
        for i = #out, 1, -1 do
            if out[i] ~= held then out[i] = st return end
        end
    end
    if keep then put(keep) end
    if #out > 0 and not out[1].rank.admitted then
        local least
        for _, st in ipairs(sts) do
            if not least or st.rank.sum_die < least.rank.sum_die - M.DUST then least = st end
        end
        local has = false
        for _, f in ipairs(out) do
            if f.rank.sum_die <= least.rank.sum_die + M.DUST then has = true end
        end
        if not has then put(least, keep) end
    end
    local is, rest = {}, {}
    for _, f in ipairs(out) do is[f] = true end
    for _, st in ipairs(sts) do
        if not is[st] then rest[#rest + 1] = st end
    end
    return out, rest
end

-- whether act `x` comes before `y` by its own score, its key breaking a tie: the one order the
-- beam's step retry, a job's waits, the goal acts and the win's mirror (ADR 0492) pick acts by
local function betterOwn(x, y)
    if (x.own or 0) ~= (y.own or 0) then return (x.own or 0) > (y.own or 0) end
    return key(x) < key(y)
end

-- key(act)'s inverse: the act's identity { unitId, act, move, targetId | obstacle, dropAt, canto,
-- slot (a spare's: slotKey), terrain (a chest Take's) } read back, for a forced replay's act no
-- candidate offered
-- (botrun). It raises on a string no key gave.
local function unkey(k)
    local id, act, x, y, tgt = k:match("^(%-?%d+)>([%w_]+)@(%-?%d+),(%-?%d+)>(.*)$")
    if not id then error("planner.lua: not an act key: " .. k) end
    local a = { unitId = tonumber(id), act = act, move = { x = tonumber(x), y = tonumber(y) } }
    -- a strike with another of the unit's weapons (#642): key's last suffix, so read first
    local again = tgt:match("^(.-)%^$")
    if again then tgt, a.again = again, true end
    local rest, slot = tgt:match("^(.-)#(%d+)$")
    if rest then tgt, a.slot, a.slotKey = rest, tonumber(slot), true end
    local dx, dy
    rest, dx, dy = tgt:match("^(.-)~(%-?%d+),(%-?%d+)$")
    if rest then
        tgt, a.canto = rest, { x = tonumber(dx), y = tonumber(dy) }
    end
    rest, dx, dy = tgt:match("^(.-)/(%-?%d+),(%-?%d+)$")
    if rest then
        tgt, a.dropAt = rest, { x = tonumber(dx), y = tonumber(dy) }
        -- a Summon names the tile its Phantom appears on, as a Drop names its tile
        if act == "summon" then a.summonAt, a.dropAt = a.dropAt, nil end
    end
    local ox, oy = tgt:match("^(%-?%d+),(%-?%d+)$")
    local lock = tgt:match("^lock(.+)$")
    if lock then
        a.terrain = tonumber(lock) or lock
    elseif ox then
        a.obstacle = { x = tonumber(ox), y = tonumber(oy) }
    elseif tgt ~= "nil" then
        a.targetId = tonumber(tgt) or error("planner.lua: not an act key: " .. k)
    end
    return a
end

-- Every act the candidates `cands` (Bot.candidates') offer, by its key: { a, uid } each, the
-- first offer of a key kept. A strike's spares (#642, Bot's `spares`) are offered too, each by
-- its own key: a plan that played one names it so, and a replan's rest (opts.rest) or a forced
-- replay (botrun) that looked only at the acts lost its strike or raised on its key.
local function offeredByKey(cands)
    local out = {}
    local function put(a, uid)
        local k = key(a)
        if not out[k] then out[k] = { a = a, uid = uid } end
    end
    for _, c in ipairs(cands) do
        for _, x in ipairs(c.acts) do
            put(x, c.unit.id)
            for _, b in ipairs(x.spares or {}) do put(b, c.unit.id) end
        end
    end
    return out
end

-- One act's identity and a plan's, for the diagnostics too: a forced replay, its DIAG line and
-- the audit name a plan by this list (botrun, montecarlo.py), never by a second spelling
M.key, M.keysOf, M.unkey, M.offeredByKey = key, keysOf, unkey, offeredByKey

-- whether a plan takes the Seize
local function seizesIn(st)
    for _, x in ipairs(st.acts) do
        if x.act == "seize" then return true end
    end
    return false
end

-- An enemy phase outcome's strikes, by the unit struck: the blows it takes (takenDist each).
-- A berserk strike's striker (t.berserk, sight's: the player's berserked unit in the berserk
-- phase, #660) takes its target's counter (counterDist) as a blow too: a player unit's death.
local function blowsOn(strikes)
    local out = {}
    for _, s in ipairs(strikes) do
        out[s.target] = out[s.target] or {}
        table.insert(out[s.target], s.takenDist)
        if s.berserk and s.counterDist then
            out[s.enemy] = out[s.enemy] or {}
            table.insert(out[s.enemy], s.counterDist)
        end
    end
    return out
end

local copy = Board.copy

-- The weapon uses an exchange spends when its target stands on `hp` (#644 review): `at` =
-- { [HP the target had lost when the blow came] = expected uses } (sight's wearAt, M.wornBy over
-- the game's played ways). The ways were played at the target's own HP; an earlier blow of the
-- plan leaves it on less, its death comes sooner, and a blow thrown once it had lost `hp` or
-- more is never thrown. Nothing when the exchange gives no count. Pure.
function M.wearAt(at, hp)
    local n = 0
    for lost, uses in pairs(at or {}) do
        if lost < hp then n = n + uses end
    end
    return n
end

-- The waits a way of a judged plan makes (sight's M.areaWake): `blues` = the way's blues, of
-- which each that acts waits; and each acting unit in `dead` (its counter killed it): the game
-- runs the Misc events after the action whether or not the actor lived (playerphase.c:98-99,
-- cp_perform.c:85-86), and a dead actor is in no board list. `planned` = the plan's entries
-- ({ unit, x, y, acted, order }); a unit whose act was not played is `unacted` (acted false) and
-- waits nowhere. Pure.
function M.waitsIn(planned, dead, blues)
    local out = {}
    for _, p in ipairs(planned) do
        if p.acted and dead[p.unit.id] then out[#out + 1] = p end
    end
    for _, p in ipairs(blues) do
        if p.acted then out[#out + 1] = p end
    end
    return out
end

-- The playout judge (PT_PLAYOUT, #764, ADR 0512): how many times each finalist is played
-- through the game's own enemy phase.
M.PLAYOUT_DICE = 4
-- The judge's mode from PT_PLAYOUT (Nicolas, 2026-12-08: on by default, after the #764 laps:
-- judge on lost 425 units to judge off's 658 over the same 96 chapter runs). Unset or "1": the
-- finalists are played; "all": every judged plan too; "0" or "off": the rank alone picks, the
-- old bot. Anything else raises. Pure. -> "1" | "all" | nil (off)
function M.playoutMode(v)
    if v == nil or v == "" or v == "1" then return "1" end
    if v == "all" then return "all" end
    if v == "0" or v == "off" then return nil end
    error("PT_PLAYOUT: 1, all, 0 or off, not " .. tostring(v))
end
-- The way of `ways` ({ p }, the judge's, by chance) the cumulative chance `u` (0..1) falls in.
-- Pure. -> its index
function M.wayAt(ways, u)
    local acc = 0
    for i, w in ipairs(ways) do
        acc = acc + w.p
        if u < acc then return i end
    end
    return #ways
end
-- Dice k's seed for decision `d` (InitRN's): fixed by the two, never the game's own state. Pure.
function M.playoutSeed(d, k) return (d * 7919 + k * 104729) % 0x7FFFFFFF + 1 end
-- One finalist `st` played M.PLAYOUT_DICE times: dice k on the way its stratum (k - 0.5) / n
-- falls in (M.wayAt over st.playWays). `play(plan, k, ids)` -> INSPECT.playout's result. A
-- protected unit dead after it, or dead to the way's own counter, is a death; a game over is one
-- the phase reached, or a unit whose death ends the game (`gameOver`, by charId) dead in the
-- way. Pure. -> { st, over, deaths, dice = { { deaths, dead (their ids), way (its index),
-- gameover, won, frames } }, failed }
function M.playoutRow(st, gameOver, play)
    local ids, ends = {}, {}
    for _, pr in ipairs(st.protected or {}) do
        ids[#ids + 1] = pr.id
        ends[pr.id] = gameOver[pr.charId] or nil
    end
    -- an owed recruit the plan leaves unTalked (st.pending): its death is a death, as the rank
    -- prices it (Goals.worth: one W.death), though it is no protected unit
    for _, pr in ipairs(st.pending or {}) do ids[#ids + 1] = pr.id end
    local row = { st = st, over = 0, deaths = 0, dice = {} }
    -- an owed recruit the plan's own strike fells meets no die (the playouts play the enemy phase
    -- only), so it is a death on the dice its stratum falls under its chance, as the ways are
    -- split (M.wayAt): chance p of 0.75 over 4 dice is 3 deaths, not 3 expected ones (ADR 0533;
    -- vanilla Ch13 s4003: the judge picked Amelia's killer, 0 deaths, over the plans that kept
    -- her, 1). Not twice with st.pending: a recruit the strike felled is dead on that die whatever
    -- the phase reads of her.
    local struck = {}
    for id, p in pairs(st.recruitHit or {}) do
        if p > 0 then struck[#struck + 1] = { id = id, p = p } end
    end
    table.sort(struck, function(a, b) return a.id < b.id end)
    for k = 1, M.PLAYOUT_DICE do
        local wi = M.wayAt(st.playWays, (k - 0.5) / M.PLAYOUT_DICE)
        local w = st.playWays[wi]
        local r = play(w.plan, k, ids)
        if r.ended then
            row.failed = r.ended
            return row
        end
        local dead, over, felled = {}, r.gameover == true, {}
        for _, f in ipairs(struck) do
            if (k - 0.5) / M.PLAYOUT_DICE < f.p then
                dead[#dead + 1], felled[f.id] = f.id, true
            end
        end
        for _, id in ipairs(ids) do
            if not felled[id] and (w.dead[id] or r.dead[id]) then
                dead[#dead + 1] = id
                if w.dead[id] and ends[id] then over = true end
            end
        end
        row.deaths = row.deaths + #dead
        if over then row.over = row.over + 1 end
        row.dice[k] = { deaths = #dead, dead = dead, way = wi, gameover = over or nil,
                        won = r.won or nil, frames = r.frames }
    end
    return row
end
-- The finalist the playouts pick of `rows` (M.playoutRow's, in rank order): the fewest game
-- overs, then the fewest deaths, then the first (the rank's). Pure.
function M.playoutPick(rows)
    local best
    for _, r in ipairs(rows) do
        if not best or r.over < best.over or (r.over == best.over and r.deaths < best.deaths) then
            best = r
        end
    end
    return best
end

-- A finalist's staged board for sight.nextPhase: its first phase as the judge played it.
function M.staged(st)
    local ph = st.phase
    return { blues = ph.blues, waits = ph.waits, gone = ph.gone, reds = ph.reds, redWear = ph.redWear,
             joined = ph.joined, summons = ph.summons, opened = ph.opened, carry = ph.carry,
             trades = ph.trades, loads = ph.loads }
end

-- A Trade act's two ends, holder (who has the item) and taker (bot.lua tradeAct: the actor takes
-- from its target, or gives to it with `gives`). Pure.
function M.tradeEnds(a)
    if a.gives then return a.unitId, a.targetId end
    return a.targetId, a.unitId
end

-- The items a plan's Trades move, for the sandbox's bags (sight's stagePhase, ADR 0483): each
-- Trade act as { holder, taker, item, uses, back } (bot.lua tradeAct: the actor takes from its
-- target, or gives to it with `gives`). Pure.
function M.tradesIn(acts)
    local out = {}
    for _, a in ipairs(acts) do
        if a.act == "trade" then
            local holder, taker = M.tradeEnds(a)
            out[#out + 1] = { holder = holder, taker = taker, item = a.item, uses = a.uses,
                              back = a.back }
        end
    end
    return out
end

-- The chest openers a plan's Trades leave (ADR 0485), into `opens` (st.opens: unit id -> the
-- chance it keeps one): in act order, a holder whose Trade hands away its last chest opener
-- (bot.lua tradeAct's `spends`) opens none after it, and a taker the item opens a chest for
-- (`restores`) is given back the keep it had before an earlier Trade of the plan spent it (a
-- theft's keep survives the round trip). A taker is never made a
-- chest's new taker here: the goals' takers are fixed when the decision starts. Pure.
function M.opensAfterTrades(acts, opens)
    local spent = {}   -- unit id -> { prev = its keep before the spend (a theft's, or nil) }
    for _, a in ipairs(acts) do
        if a.act == "trade" then
            local holder, taker = M.tradeEnds(a)
            if a.spends then
                spent[holder] = spent[holder] or { prev = opens[holder] }
                opens[holder] = 0
            end
            if a.restores and spent[taker] then opens[taker], spent[taker] = spent[taker].prev, nil end
        end
    end
    return opens
end

-- The chance either of two independent events happens: 1 - (1 - a)(1 - b). The one fold of
-- chances: the plan's win and its counters' (winOf), a later phase's win and deaths (the
-- lookahead's), a protected unit's deaths over the plan's (overAll).
function M.either(a, b) return 1 - (1 - a) * (1 - b) end

-- Whether enemy `e` is the unit whose death is the "boss" win: the one `bossId`
-- (sight.objective.boss) names, else any CA_BOSS unit (a Defeat Boss goal whose boss has no row).
-- A second CA_BOSS on a map is no win: its death ends nothing. Pure.
function M.isWinBoss(e, bossId)
    return e.isBoss == true and (bossId == nil or e.charId == bossId)
end

-- The kind of win the planner prices for `objective` (sight.objective): "boss" when the boss's
-- death ends the chapter -- a Defeat Boss goal, or any other goal window beside a Misc
-- DefeatBoss event (vanilla Ch13: a Survive window, `DefeatBoss(EndingScene)`; sight.objective.boss
-- names that boss) -- else the goal's own kind. The one owner of "this boss's death is the win"
-- (#721), with M.isWinBoss. Known gap: a Rout stays a Rout (one kind is priced), so a Rout map
-- whose boss's death ends it early is priced as a plain kill.
function M.winKind(objective)
    if objective == nil then return nil end
    if objective.kind ~= "rout" and (objective.kind == "boss" or objective.boss) then return "boss" end
    return objective.kind
end

-- Whether the death of enemy `id` ends the chapter, on a board with `left` red units (a Rout's
-- count, the plan's: sight.redCount less the plan's kills), `byId` the board's units:
-- -> ends(id, gone), `gone` (optional) the ids dead since that count. The boss on a Defeat Boss
-- map; on a Rout map the last red unit standing. Not a Seize map's throne holder: its death
-- opens the Seize and ends nothing (ADR 0405: the Seize is the win). The judge's `fell` and
-- the lookahead's second phase (M.secondRead's `won`) read it alike. Pure.
function M.endsIn(objective, left, byId, bossId)
    return function(id, gone)
        local e = byId[id]
        -- a red unit only: the player's berserked unit strikes in a phase too (#660)
        if e == nil or e.faction ~= "red" or (gone and gone[id]) then return false end
        if objective == "boss" then return M.isWinBoss(e, bossId) end
        if objective ~= "rout" then return false end
        local n = left
        for g in pairs(gone or {}) do
            if byId[g] and byId[g].faction == "red" then n = n - 1 end
        end
        return n == 1
    end
end

-- The chance a counter in `strikes` (an enemy phase's, sight's: enemy, target, felled) fells an
-- enemy `ends(id, gone)` names, each counter weighted by the chance its unit is there to make
-- it (`alive[target]`, 1 when not given) -> that chance, and the targets whose counter can.
-- The judge's `fell` and the second phase's (M.secondRead) both. Pure.
function M.fellBy(strikes, ends, gone, alive)
    local stands, by = 1, {}
    for _, s in ipairs(strikes) do
        if ends(s.enemy, gone) then
            local p = (s.felled or 0) * (alive and alive[s.target] or 1)
            stands = stands * (1 - p)
            if p > 0 then by[#by + 1] = s.target end
        end
    end
    return 1 - stands, by
end

-- What a lookahead's second phase `r` (sight.nextPhase's) reads of the units the first phase
-- may strike (`hit`), each alive at its start at the HP r.hp gives it -> second (each one's
-- death chance in it), lost (its HP lost in it, and to a counter in the army's reply), over
-- (the chance any unit not in `worn` dies, as struckIn's `none` reads it: the game over's
-- share), won (the chance the chapter ends there, M.endsIn's `ends` naming the enemy: killed
-- by the army's reply, or felled by our counter to its own strike in the second phase). The
-- enemies the first phase's counters removed (r.fell) and the reply's kills, each taken as
-- made as nextPhase takes them, are gone before the next is read (a Rout's last enemy). A kill
-- or a counter counts only as far as its unit lives the first phase (`alive`, the judge's:
-- nextPhase plays that phase along its expected way, so a unit it leaves standing may still
-- die there). `struckIn` is the judge's; `worn` the units the wear read (ADR 0421), whose
-- later phases are its reading. `keep` (optional, strike -> bool) narrows the strikes struckIn
-- reads to those it keeps (M.statusRead's); the kills and the win read the whole phase. Pure
-- given struckIn and ends.
function M.secondRead(r, hit, struckIn, worn, ends, alive, keep)
    worn = worn or {}
    ends = ends or function() return false end
    local live, unworn = {}, {}
    for _, u in ipairs(hit) do
        local hp = r.hp and r.hp[u.id] or 0
        if hp > 0 then
            live[#live + 1] = { id = u.id, charId = u.charId, hp = hp }
            if not worn[u.id] then unworn[#unworn + 1] = live[#live] end
        end
    end
    local gone = {}
    for _, id in ipairs(r.fell or {}) do gone[id] = true end
    local second, lost, over = {}, {}, 0
    -- the counter each killer took in the army's reply (sight.nextPhase's .reply): HP the
    -- plan loses between the phases, as the first phase's strikes are. A kill there of the
    -- enemy whose death ends the chapter is the win at the kill's chance (#641: Morva, charId
    -- 0x41, wounded by a bait's counters, dies to the next turn's blow)
    local won = 0
    for _, k in ipairs((r.reply or {}).kills or {}) do
        lost[k.unit] = (lost[k.unit] or 0) + (k.lost or 0)
        if ends(k.enemy, gone) then
            won = M.either(won, (k.p or 0) * (alive and alive[k.unit] or 1))
        end
        gone[k.enemy] = true
    end
    local fell = 0
    for _, o in ipairs(r.outcomes or { { p = 1, strikes = r } }) do
        local read = o.strikes
        if keep then
            read = {}
            for _, t in ipairs(o.strikes) do
                if keep(t) then read[#read + 1] = t end
            end
        end
        local res, none = struckIn(read, live)
        for _, u in ipairs(live) do
            second[u.id] = (second[u.id] or 0) + o.p * res[u.id].d
            lost[u.id] = (lost[u.id] or 0) + o.p * res[u.id].t
        end
        if #unworn < #live then none = select(2, struckIn(read, unworn)) end
        over = over + o.p * (1 - none)
        fell = fell + o.p * M.fellBy(o.strikes, ends, gone, alive)
    end
    return second, lost, over, M.either(won, fell)
end

-- The army's units a plan's judged phase leaves berserked or asleep (`casts`, st.casts: the
-- status staves it casts, by target), as the lookahead's first phase leaves them: a Berserk or
-- Sleep whose hit lands on the expected way (Board.castLands), on a blue unit (`byId`). -> a
-- set of ids, or nil for none. Their cost comes in the phase after: a berserked unit strikes
-- its own side in the berserk phase, a sleeping one neither counters nor moves (ADR 0433), and
-- the judged phase reads neither (ADR 0544). Pure.
function M.statusLands(casts, byId)
    local out
    for id, c in pairs(casts or {}) do
        local u = byId[id]
        if u and u.faction == "blue" and Board.castLands(c.p)
                and (c.status == Board.STATUS_BERSERK or c.status == Board.STATUS_SLEEP) then
            out = out or {}
            out[id] = true
        end
    end
    return out
end

-- What a lookahead's second phase `r` (sight.nextPhase's) reads of the units the first phase
-- may strike (`hit`), by the strikes a status the first phase landed takes part in (`statused`,
-- M.statusLands'): those its unit makes (a berserk strike, whose counter its striker takes:
-- blowsOn) and those made on it (asleep, it gives no counter). -> { [id] = death chance }, each
-- alive at the HP r.hp gives it. The cap reads it for the "status" trigger (ADR 0544); the
-- rest of the second phase stays out of the cap (ADR 0470). Pure given struckIn.
function M.statusRead(r, hit, struckIn, statused)
    local second = M.secondRead(r, hit, struckIn, nil, nil, nil, function(t)
        return statused[t.enemy] or statused[t.target]
    end)
    return second
end

-- What makes a decision irreversible enough to look a second enemy phase ahead (FR-017), over
-- the finalists `fin` (complete plans: acts with unitId, move, act): a door opened or a wall
-- struck ("breach"); a unit stepping into a boss's reach from outside it ("boss": its
-- end tile under sight.threat, its start tile not); a finalist with the assault's bait in it
-- ("bait", #641: its worth is the next turn's kill, which only the second phase reads, and
-- reads as a win only where that kill ends the chapter (endsIn: not a Seize map's holder); vanilla
-- E_20's Ephraim, charId 0x0F, baited Morva from inside her danger zone, so no "boss" fired and
-- the bait ranked on progress alone); a scripted arrival that lands before the second phase
-- ("arrival", ADR 0525: sight.arrivalsDue's second) within its MOV + reach of a tile a finalist
-- leaves one of our units or a green on (Manhattan, no terrain: it over-reads, as a trigger
-- may). The second phase places the wave where the game lands it (sight.nextPhase), which ADR
-- 0389 dropped this trigger for lacking; the next phase's own arrivals are in the judged phase
-- already. A Berserk or Sleep a finalist's judged phase lands on one of our units ("status",
-- M.statusLands, ADR 0544): what it costs is played only in the phase after. `enemies` are the
-- ones in sight and those a retry remembers (Bot.candidates' ctx.threats, ADR 0399): a
-- remembered boss in fog is a boss whose reach a unit steps into.
-- -> the kinds, sorted, or nil.
function M.triggers(fin, byId, enemies, sight)
    local hit = {}
    local due = sight.arrivalsDue and select(2, sight.arrivalsDue()) or {}
    if #due > 0 then
        for _, st in ipairs(fin) do
            local at = {}
            for id, u in pairs(byId) do
                if u.onField and not u.dead and (u.faction == "blue" or u.faction == "green") then
                    at[id] = { x = u.x, y = u.y }
                end
            end
            for _, a in ipairs(st.acts) do
                if at[a.unitId] and a.move then at[a.unitId] = endTile(a) end
            end
            for _, t in pairs(at) do
                for _, w in ipairs(due) do
                    if Board.distance(w.x, w.y, t.x, t.y) <= (w.mov or 0) + (w.reach or 0) then
                        hit.arrival = true
                    end
                end
            end
        end
    end
    local bosses = {}
    for _, e in ipairs(enemies or {}) do
        if e.isBoss and sight.threat then bosses[#bosses + 1] = sight.threat(e) end
    end
    for _, st in ipairs(fin) do
        if M.statusLands(st.casts, byId) then hit.status = true end
        for _, a in ipairs(st.acts) do
            if a.act == "door" or a.obstacle then hit.breach = true end
            if a.why == "bait" then hit.bait = true end
            local u = byId[a.unitId]
            for _, reach in ipairs(u and bosses or {}) do
                local at = endTile(a)
                if reach(at.x, at.y) > 0 and reach(u.x, u.y) == 0 then hit.boss = true end
            end
        end
    end
    local out = {}
    for k in pairs(hit) do out[#out + 1] = k end
    table.sort(out)
    return #out > 0 and out or nil
end

-- The beam's cut at one depth: `nxt`, the grown plans best score first, down to `width`. The
-- same acts in another order end on the same board: only the best order is kept, or the
-- permutations of one plan fill the beam (ch02 turn 5: all four plans judged were one plan, and
-- the only one left Marty to two Brigands). `opens(n)`, when given, names the ledger goal no act
-- on the board takes yet that plan n's kills and doors offer an act for (M.plan's `unoffered`):
-- after the best plan, the best that opens each such goal keeps a place, then the rest fill by
-- score. Such a change is worth what it opens, scored a depth later on the re-listed menus, and
-- scores low on its own (vanilla Ch14 s4005, lap v354: Rennac remembered on every door turn, the
-- strike on the Shaman standing on L'Arachel's Talk tile in no plan, the four kept all killing
-- the same two reds; he left the map in 12 of 12). Whether to take it stays the rank's call.
-- One plan's acts as a key: in order (`set` false: a heal after a blow is not the heal before
-- it), or as a set (the same acts in any order end on the same board)
local function actsKey(acts, set)
    local k = {}
    for _, x in ipairs(acts) do k[#k + 1] = key(x) end
    if set then table.sort(k) end
    return table.concat(k, "|")
end

function M.trim(nxt, width, opens)
    local seenSet, kept, opened, n = {}, {}, {}, 0
    local function keep(st)
        if not st or n == width or kept[st] then return end
        local set = actsKey(st.acts, true)
        if not seenSet[set] then
            seenSet[set], kept[st], n = true, true, n + 1
        end
    end
    keep(nxt[1])
    for _, st in ipairs(opens and nxt or {}) do
        local id = opens(st)
        if id and not opened[id] then opened[id] = true; keep(st) end
    end
    for _, st in ipairs(nxt) do keep(st) end
    -- in `nxt`'s own order, best score first: no sort, so ties stay as the grow loop left them
    local beam = {}
    for _, st in ipairs(nxt) do
        if kept[st] then beam[#beam + 1] = st end
    end
    return beam
end

function M.plan(Bot, board, sight, style, opts)
    -- the greens whose death spoils the clear besides an escort and a recruit (botrun's read of
    -- the ending, #788): M.greenPaid's `gated`, one read for every place a green is charged
    local gated = opts and opts.gated
    local W = M.WEIGHTS[style.aggression]
    if not W then error("planner.lua: no weights for style " .. tostring(style.aggression)) end
    local cap = M.styleCap(style)
    -- each unit's own cap (a trainee's in a skirmish, M.unitCap)
    local function capOf(charId) return M.capOf(style, charId) end
    -- the units this retry remembers losing on this turn or later (Timeline.lossesFrom): a
    -- player who lost one to a trap set a turn or two before reads it further ahead on the
    -- retry. The lookahead reads them on every decision until then. A protected one's admission
    -- (the army's, and a green whose death ends the game) takes its second phase (below), the one
    -- place the cap reads it (ADR 0514; ADR 0470 stands for every other unit); another green's
    -- death is priced as always (green_die, value), now on the second phase too
    local remembered = style.memory and Bot.Timeline.lossesFrom(style.memory, board.turn)
    local odds = sight.odds
    -- a strike's counter at the HP the plan's earlier blows leave its target (score's)
    local counterAt = assert(sight.counterAt, "planner.lua: the sight gives no counterAt")
    -- the HP a unit keeps at its likeliest surviving outcome (ADR 0463); 1 when none is left
    -- alive (a sure death: the plan's `gone` or the counter's `die` carries it)
    local function likeliest(dists, hp) return sight.likeliestLeft(dists, hp) or 1 end
    -- score's pure reads, one table so no call passes them out of order
    local reads = { odds = odds, likeliest = likeliest, counterAt = counterAt }
    -- sight's split floor, one bound for the whole judged plan (ADR 0415)
    local floor = assert(sight.splitFloor, "planner.lua: the sight gives no splitFloor")
    -- opts.offer: the acts read on another board (a full-information replay's: the fogged
    -- one, whose game is the one that plays them), judged on this one -- with this board's
    -- enemies, so the trigger, the assault and the record see one the fog hid there
    local offer = opts and opts.offer
    -- opts.at (botrun's, optional): where this call is, kept as it goes for the record of a
    -- decision cut short (botrun's M.DECISION_FRAMES): { stage, judged, phases }
    -- (a call without it writes nothing: the planner is called thousands of times a run)
    local now = opts and opts.at
    if now then now.stage, now.judged, now.phases = "propose", 0, 0 end
    local cands, ctx
    if offer then
        local enemies, threats = Bot.enemiesOf(board, sight)
        cands, ctx = offer.cands, setmetatable({ enemies = enemies, threats = threats },
                                               { __index = offer.ctx })
    else
        cands, ctx = Bot.candidates(board, sight, style, opts)
    end
    if #cands == 0 then return nil, nil, { phases = 0, averaged = 0, unsplit = 0, floored = 0,
                                      unjoined = 0, unloaded = 0, area_positional = 0,
                                      area_truncated = 0 } end
    if now then now.stage = "search" end
    local byId = {}
    for _, u in ipairs(board.units) do byId[u.id] = u end
    local objective = M.winKind(sight.objective)
    local winBoss = sight.objective and sight.objective.boss
    local gameOver = Bot.gameOver(sight)
    -- the chance the plan's blows on red `id` together kill it, at its own HP (sight.odds over
    -- st.kill): the advance's materiality, the judge's gone-or-standing and the forfeit's sure
    -- kill all read this one composition
    local function killOdds(st, id)
        return (odds(st.kill[id], byId[id].hp))
    end
    -- the HP a heal tile gives each enemy at its own phase's start (sight.terrainHeal), read once
    -- an enemy for the whole search: its tile and max HP do not move through our phase. Required:
    -- a sight without it would hide the bug (#709).
    local healMemo = {}
    local function healOf(e)
        local h = healMemo[e.id]
        if h == nil then h = sight.terrainHeal(e); healMemo[e.id] = h end
        return h
    end
    -- in a skirmish, the experience a strong unit's kill of red `e` takes from the trainees: the
    -- most a fielded trainee would earn killing it (sight.killExp, the game's count), read once
    -- an enemy for the whole search. Required there: without it the charge would fall back on
    -- the striker's own experience, the near-nothing a promoted unit earns (run tr764: Seth
    -- took 25 kills a skirmish, his own 2 experience each charged ~0.06 turns)
    local forgoneOf
    local trainingSet = style and style.skirmish and traineeSet(style)
    if trainingSet then
        local killExp = assert(sight.killExp, "planner.lua: a skirmish's sight gives no killExp")
        local learners = {}
        for _, u in ipairs(board.units) do
            if u.faction == "blue" and u.onField and not u.dead and trainingSet[u.charId] then
                learners[#learners + 1] = u
            end
        end
        local memo = {}
        forgoneOf = function(e)
            local x = memo[e.id]
            if x == nil then
                x = 0
                for _, u in ipairs(learners) do x = math.max(x, killExp(u, e)) end
                memo[e.id] = x
            end
            return x
        end
    end
    local start = { score = 0, base = 0, acts = {}, expect = {}, used = {}, tiles = {},
                    gone = {}, enemyHp = {}, hp = {}, took = {}, recruitHit = {}, win = 0,
                    fought = {}, healed = {}, healOf = healOf, forgoneOf = forgoneOf,
                    walls = {}, opened = {}, objective = objective, winBoss = winBoss,
                    recruits = ctx.recruits or {}, loose = ctx.looseRecruits or {},
                    gameOver = gameOver, kill = {}, carry = {}, wear = {}, redWear = {},
                    refreshed = {}, summons = {}, phantoms = {}, trained = 0 }
    -- the Phantoms (the game's summon characters): their deaths cost nothing (loss), not a unit's of the party
    for id in pairs(sight.phantoms and sight.phantoms() or {}) do start.phantoms[id] = true end
    -- who carries whom as the plan leaves it: [carried id] = { by = carrier id } while carried,
    -- { x, y } once dropped (score's fx.carry, fx.drop); the board's carries to start
    for _, u in ipairs(board.units) do
        if u.carriedBy and not u.dead then start.carry[u.id] = { by = u.carriedBy } end
    end

    -- Whether `id` ends an earlier act of the plan off the tile it stands on now. The game
    -- was asked which heals reach whom with every unit where it stands (sight.heals), so a
    -- heal on a unit the plan has moved has no answer behind it: the Staff command may not
    -- be there at all (ch03, 2026-10-27).
    local function moved(st, id)
        local u = byId[id]
        for _, x in ipairs(st.acts) do
            if x.unitId == id then
                local at = endTile(x)
                return not u or at.x ~= u.x or at.y ~= u.y
            end
        end
        return false
    end

    -- The goals still open (goals.lua), and each one's chance on the board as it stands, every
    -- unit yet to act where it is: a plan earns what it changes of worth x chance. A march at
    -- full speed keeps a goal's chance, holding back loses a turn of it, a Visit or a Talk
    -- takes it; the win closes every other goal still open, so it costs what they were worth.
    local goals = Goals.list(board, sight, style, ctx)
    -- each loot goal by its looter's id: a plan's kill of it takes the goal (score's fx.took)
    start.loots = {}
    for _, g in ipairs(goals) do
        if g.kind == Goals.LOOT then start.loots[g.unitId] = g.id end
    end
    -- A remembered recruit (a pending row, "recruit:arrival:<charId>", ADR 0436) is the unit of
    -- its character on the board: one a roof hid when the row was made is Talked to by its own
    -- id once a plan's door opens on it. `goalKey` names the row a Talk on it takes, and
    -- `recruitOf` the unit whose blows spare or kill the row's recruit. Without it the Talk took
    -- "recruit:<id>", no goal at all, and the plan that recruited him was worth nothing more
    -- (vanilla Ch14 s4005, p545a attempt 2: the Talk on Rennac, charId 0x1C, in the beam and
    -- outranked by 1.2).
    -- The row exists only while no unit of that character is on the field or carried (Bot's
    -- recruitsOf), so its unit is one off the field; were there two, the first in the board's
    -- order is the row's, every read the same.
    local alias, recruitOf = {}, {}
    for _, g in ipairs(goals) do
        if g.kind == "recruit" and type(g.unitId) == "string" then
            for _, u in ipairs(board.units) do
                if not recruitOf[g.id] and u.charId == g.charId and u.faction ~= "blue"
                        and not u.dead then
                    alias["recruit:" .. u.id], recruitOf[g.id] = g.id, u.id
                end
            end
        end
    end
    local function goalKey(id) return id and (alias[id] or id) end
    -- the ledger goal act `a` takes (takes, by the remembered row's key)
    local function takesGoal(a) return goalKey(takes(a)) end
    -- the goals' turns: the game's own, through a door or wall where that is the shorter way
    local turnsTo = ctx.turnsTo
    -- the same read on the board plan `st` leaves, its units at `pos` (positions): a wall it
    -- struck has the HP the plan leaves it (st.walls), and each unit that can strike a wall
    -- stands where the plan puts it, so a strike, or a striker brought into reach, is worth the
    -- turns it takes off every way through that wall, and a striker led away costs them (#655;
    -- bot.lua's ctx.turnsOn). So is a kill of a red that never moves (st.gone): its tile, which
    -- barred the walk, reads open (#767)
    local function turnsOn(st, pos)
        return ctx.turnsOn and ctx.turnsOn(st.walls, pos, st.gone) or turnsTo
    end
    local function positions(st, alive)
        local pos = {}
        for _, u in ipairs(ctx.blues) do
            pos[u.id] = { x = u.x, y = u.y, acted = u.acted, alive = alive and alive[u.id] or 1,
                        opens = st.opens and st.opens[u.id] }
        end
        -- a unit a Rescue carries is off the map with its carrier (bmunit.c UnitRescue): it
        -- stands on its carrier's planned tile, not the one it started on, until a Drop sets
        -- it on act.dropAt (UnitDrop)
        local carried = {}
        for _, a in ipairs(st.acts) do
            local p = pos[a.unitId]
            if p then
                local at = endTile(a)
                p.x, p.y, p.acted = at.x, at.y, true
            end
            if a.act == "rescue" and a.targetId then
                carried[a.targetId] = a.unitId
            elseif a.act == "drop" and a.targetId and a.dropAt then
                carried[a.targetId] = nil
                local d = pos[a.targetId]
                if d then d.x, d.y = a.dropAt.x, a.dropAt.y end
            end
        end
        for id, by in pairs(carried) do
            local p, c = pos[id], pos[by]
            if p and c then p.x, p.y = c.x, c.y end
        end
        return pos
    end
    -- the goal as a plan that kills its looter reads it: no closing date (ADR 0483). One open
    -- copy per goal, shared by every plan that kills its looter
    local function keptOf(g)
        if not g.kept then
            g.kept = copy(g)
            g.kept.closes = nil
        end
        return g.kept
    end
    -- a goal's chance on the board a plan leaves. A carried recruit is talked to only once set
    -- down (TalkCommandUsability lists units on the map), so its goal is at its carrier's tile
    -- and a turn later (GAMMA) while carried; at the drop tile once dropped. `kills`: read it
    -- as a plan that kills its looter would, whatever `st` does to it (the ledger's read)
    local function chanceOf(st, g, pos, read, kills, ungated)
        -- the looter that closes the tile dies in the plan: the tile stays open (ADR 0483;
        -- vanilla Ch16's east thief looted (20,5) while no strike on it was worth anything)
        if g.closer and (kills or st.gone[g.closer]) then g = keptOf(g) end
        local c = g.kind == "recruit" and (st.carry or {})[g.unitId]
        read = read or turnsOn(st, pos)
        if not c then return Goals.chance(g, pos, Goals.GAMMA, read, ungated) end
        local at, late = c, 1
        if c.by then
            at, late = pos[c.by] or byId[c.by] or g.tile, Goals.GAMMA
        end
        local moved = copy(g)
        moved.tile = { x = at.x, y = at.y }
        return Goals.chance(moved, pos, Goals.GAMMA, read, ungated) * late
    end
    -- `open`: the ledger's read, each goal a looter closes read as a plan that kills it would
    -- (keptOf). A goal its looter closes before any taker arrives reads 0 on the decision's
    -- board, and a chance-0 goal has no row; but a kill keeps it, so it is still to get, and a
    -- win that leaves it, or a plan that lets its looter take it, forfeits it (ADR 0504; vanilla
    -- Ch16 s4009 a2, k764m: a Thief stood by (20,1) and (20,3) from turn 13, both read closed,
    -- and the turn-14 win that killed it and the boss read no forfeit). Whether an act strikes
    -- the looter at this decision is no test: the units that can have often acted by the
    -- turn's last replan (k764o lost both chests so). The hold on the win is bounded as any
    -- row's: the looter's loot ends the goal, and a row no unit nears stalls (ctx.quietGoals)
    local before, open, can = {}, {}, {}
    do
        local pos = positions(start)
        local read = turnsOn(start, pos)
        for _, g in ipairs(goals) do
            before[g.id] = chanceOf(start, g, pos, read)
            -- the goal's reach, every taker (ungated): what the ledger lists and the win waits on
            -- is whether it can still be had, not whether the jobs would send a taker (ADR 0521)
            can[g.id] = chanceOf(start, g, pos, read, nil, true)
            open[g.id] = g.closer and chanceOf(start, g, pos, read, true, true) or can[g.id]
        end
    end
    -- the completion ledger (FR-014): what is still to get at this decision, for the rank's
    -- forfeits and botrun's seize skips
    local ledger = Goals.ledger(goals, sight, style, ctx, open)
    -- whether a goal's ledger row is feasible: only such a row's chain holds the units it unlocks
    -- (ADR 0541), for the owed set and the win's pricing both
    local function feasibleRow(g)
        local row = Goals.rowsById(ledger)[g.id]
        return row ~= nil and row.status == "feasible"
    end
    -- the chance of each dated, feasible ledger goal (the only rows `forfeited` reads this for) on
    -- the board a plan leaves, by reaching it alone: no unit's survival, no win, no opener's
    -- chance (a chest opener's death or theft is the cap's and the theft price's, ADR 0384, 0442;
    -- p.opens = nil), so a 0 here is the goal out of its window: no taker there by its deadline
    -- (ADR 0450), nor, on a tile a known red closes, before the closing turn when a take in that
    -- red's reach is over the cap (Goals.leads, ADR 0519, 0520: the plan that spends the last
    -- turn of that lead is the one that loses it, not the later one left only a take inside the
    -- closer's reach)
    -- -> { [goal id] = { before, after } }, `before` the decision's. Empty (no read at all) when
    -- the ledger has no such row.
    local dated = {}
    do
        local feasible = {}
        for _, r in ipairs(ledger) do
            if r.status == "feasible" then feasible[r.id] = true end
        end
        for _, g in ipairs(goals) do
            if g.closes ~= nil and g.kind ~= "objective" and feasible[g.id] then
                dated[#dated + 1] = g
            end
        end
    end
    local function reached(st)
        local out = {}
        if #dated == 0 then return out end
        local pos = positions(st)
        for _, p in pairs(pos) do p.opens = nil end
        local read = turnsOn(st, pos)
        for _, g in ipairs(dated) do
            if not st.took[g.id] then
                out[g.id] = { before = before[g.id], after = chanceOf(st, g, pos, read) }
            end
        end
        return out
    end
    -- the progress signal's near half (#510 fwd1 item C; botrun's rules read it): how near the objective's
    -- nearest unit is, and each still-feasible or stalled ledger goal's best taker, in turns (a
    -- stalled row stays read: a new low there makes it feasible again, ADR 0403). Goals.chance
    -- asked turnsTo for these very (unit, tile, from, beside) above (a unit's own tile is the
    -- start position, so the memo key matches turnsTo(u, tile)): no new path search. `beside`
    -- is the goal's own (Goals.beside), so the read and the chance never disagree on a recruit.
    -- `nearOn(read, pos)` takes the same readings with `read` from `pos` (a plan's end board,
    -- turnsOn's read): the idle rule's march exemption asks it whether a plan sets a new low
    -- (admit(), #698). -> goal id -> turns
    local goalById = {}
    for _, g in ipairs(goals) do goalById[g.id] = g end
    local function nearOn(read, pos)
        local function least(g)
            local n
            for _, u in ipairs(g.takerUnits) do
                local t = read(u, g.tile, pos and pos[u.id], Goals.beside(g.kind))
                if t and (not n or t < n) then n = t end
            end
            return n
        end
        local out = {}
        for _, g in ipairs(goals) do
            if g.kind == "objective" then
                local t = least(g)
                if t and (not out.objective or t < out.objective) then out.objective = t end
            end
        end
        for _, r in ipairs(ledger) do
            local g = (r.status == "feasible" or r.status == "stalled") and goalById[r.id]
            if g and g.tile and (r.kind == "visit" or r.kind == "chest" or r.kind == "recruit"
                    or r.kind == Goals.LOOT) then
                out[r.id] = least(g)
            end
        end
        return out
    end
    local nearest, nearNow = {}, nearOn(turnsTo)
    for id, t in pairs(nearNow) do nearest[#nearest + 1] = { id = id, turns = t } end
    table.sort(nearest, function(x, y) return x.id < y.id end)
    -- the army's best so far per goal: the least of botrun's lows (opts.lows, every earlier
    -- phase's reading this attempt) and this board's; a goal no earlier phase read is measured
    -- against this board alone. A plan marches only below it (#698)
    local bestNear = {}
    for id, t in pairs(nearNow) do
        bestNear[id] = Goals.lowest(opts and opts.lows and opts.lows[id], t)
    end
    -- each unit's assigned goal as the decision starts (FR-016): the recruit, village or chest
    -- it was sent to, else for a healer the nearest ally it can restore whole (ADR 0540), else its way to
    -- the objective (ctx.goalOf, the march's own), and its turns there now. Progress is what a
    -- plan cuts from those turns, the game's own (sight.turnsTo, or through a door or wall)
    local assigned, goalOf, anyHeal = {}, {}, false
    local chestAt = {}   -- "x,y" of every chest goal: a march there needs an opener (below)
    for _, g in ipairs(goals) do
        if g.kind == "chest" and g.tile then chestAt[g.tile.x .. "," .. g.tile.y] = true end
    end
    for _, u in ipairs(ctx.blues) do
        local tile = ctx.goalOf(u)
        -- the tile's kind (a Talk assignment, Bot.candidates' exploring) says whether every read
        -- of it below is beside it
        local beside = tile and ctx.beside and ctx.beside(tile) or false
        local t = tile and turnsTo(u, tile, nil, beside)
        if t then
            -- in a skirmish a trainee with no weapon (a healer: its experience is the staff's)
            -- brings the rout no nearer by marching, so its march is no progress: ranked before
            -- the score, the march outranked every heal it could make off its way (run tr764i:
            -- Natasha's heal plans lost on progress 3 to 5 turns a skirmish, a level in five)
            local unarmed = trainingSet and trainingSet[u.charId] and sight.weapons
                and #sight.weapons(u) == 0
            assigned[#assigned + 1] = { u = u, tile = tile, turns = t, beside = beside,
                                        chest = chestAt[tile.x .. "," .. tile.y],
                                        heal = tile.heal, noProgress = unarmed or nil }
            goalOf[u.id] = assigned[#assigned]
            anyHeal = anyHeal or tile.heal ~= nil
        end
    end
    -- Not nearOn: progress sums what each unit cuts from its OWN assigned way (a unit's march
    -- counts though another is nearer the same goal), nearOn takes each goal's least over its
    -- takers. The rank scores the first, the idle rule's new low reads the second (#698).
    -- A march to a chest counts in the ways the phase leaves its unit an opener (st.opens: the
    -- chance it lives and keeps one, set for a unit a thief robs of its last; ADR 0483): ranked
    -- before the score, a march that hands the thief the key outranked the stay that kept it
    -- (vanilla Ch16 s4005, replay l764a, turn 12: Eirika's stay was a turn behind)
    -- `per` (optional): filled { [unit id] = that unit's own share }, the march record's read
    -- (best.march) of why a unit's turns to its goal did not shrink
    -- A healer's goal (a.heal, ADR 0540) is the heal, not the ally's tile: a plan whose staff
    -- restores that ally has taken it, all its turns, as a Chest act takes a chest. Read off
    -- the tile alone, a heal from a staff's far reach (Physic) ended farther from the ally than
    -- a walk to its side, and progress, ranked before the score, would put the walk first.
    local function progress(st, per)
        local pos, out = positions(st), 0
        local read = turnsOn(st, pos)
        local healed
        if anyHeal then
            healed = {}
            for _, x in ipairs(st.acts) do
                if x.act == "staff" and x.targetId then healed[x.unitId .. ">" .. x.targetId] = true end
            end
        end
        for _, a in ipairs(assigned) do
            local tile, base = a.tile, a.turns
            -- the ally's tile as the plan leaves it: one that moved first is walked to where it
            -- stands, and the healer's turns before are read to that same tile (the ally's own
            -- step is no progress of the healer's, nor a loss)
            local ally = a.heal and pos[a.heal]
            if ally and (ally.x ~= tile.x or ally.y ~= tile.y) then
                tile = { x = ally.x, y = ally.y }
                base = read(a.u, tile, nil, a.beside)
            end
            local t = base and read(a.u, tile, pos[a.u.id], a.beside)
            -- the credit is capped at the turns to the ally's start tile (a.turns): an ally that
            -- stepped away is a longer walk for the healer, which is no more progress
            if base and a.heal and healed[a.u.id .. ">" .. a.heal] then
                t, base = 0, math.min(base, a.turns)
            end
            local keep = a.chest and st.opens and st.opens[a.u.id] or 1
            local share = (t and not a.noProgress) and (base - t) * keep or 0
            out = out + share
            if per then per[a.u.id] = share end
        end
        return out
    end
    -- how much the win is wanted now: its worth now (one death x (1 - GAMMA), goalTerm's)
    -- against that and everything else still open, worth x chance (score's boss credit)
    do
        local open = 0
        for _, g in ipairs(goals) do
            if g.kind ~= "objective" then open = open + Goals.worth(g, W) * can[g.id] end
        end
        local now = W.death * (1 - Goals.GAMMA)
        start.bossWant = now / (now + open)
    end
    -- the red units the plan leaves standing, as the game counts them for a Rout
    -- (sight.redCount: CountRedUnits -- the fogged, carried and hidden ones too), less the ones
    -- the plan removes: a Rout is won only when none is left, not when the last one in sight
    -- dies. A sight without the read (test_bot's fakes) counts as CountRedUnits does: every
    -- red not dead, on the field or not.
    local function redsLeft(st)
        local n = sight.redCount and sight.redCount()
        if not n then
            n = 0
            for _, u in ipairs(board.units) do
                if u.faction == "red" and not u.dead then n = n + 1 end
            end
        end
        -- a Talk takes a green recruit off too (fx.gone); the game's count holds only reds
        for id in pairs(st.gone) do
            if byId[id] and byId[id].faction == "red" then n = n - 1 end
        end
        return n
    end
    -- the chance a plan ends the chapter: a Seize or the boss's death (score's fx.win), or on
    -- a Rout map every red unit gone
    local function winChance(st)
        if objective ~= "rout" then return st.win end
        return redsLeft(st) == 0 and 1 or 0
    end
    -- Whether `id`'s death is the plan's win (#730 fix 2, ADR 0452): the Defeat-boss boss, or a
    -- Rout's last red (no other red left after the plan's kills). The one reading of "this unit's
    -- death ends the chapter" a loose recruit's forfeit is released by; an unrelated win (a
    -- Seize, another boss) does not release it.
    local function winByDeath(st, id)
        local e = byId[id]
        if not e or e.faction ~= "red" then return false end
        if objective == "boss" then return M.isWinBoss(e, winBoss) end
        if objective == "rout" then return redsLeft(st) - (st.gone[id] and 0 or 1) <= 0 end
        return false
    end
    -- `alive` (the judge's): each unit's chance to live the phase; `felled`: each recruit's
    -- chance our counter killed it; `fell`: the chance a player counter ended the chapter in
    -- the phase (the boss, or a Rout's last enemy, striking and dying: vanilla Ch5 attempt 8's
    -- boss died so on turn 5 with (5,1) still open); `rows` (optional) gets each goal's { id,
    -- kind, gold, worth, before, after }, the plan record's goalWorth
    local function winOf(st, fell) return M.either(winChance(st), fell or 0) end
    -- M.endsIn on the board plan `st` leaves (a Rout's count less the plan's kills)
    local function endsIn(st)
        return M.endsIn(objective, objective == "rout" and redsLeft(st) or 0, byId, winBoss)
    end
    -- Whether a plan advances the level (ADR 0439): it may kill a red unit (our blows, or our
    -- counters in the judged phase: a bait counts), takes a goal (a visit, chest, talk or
    -- rescue), may end the chapter, or wounds a unit the win needs (the boss of a Defeat-boss
    -- chapter, any red of a Rout). A kill, counter-kill or win chance counts only above
    -- M.ADVANCE_MIN (ADR 0458, #744). A march nearer a goal does not advance: nearing is what
    -- the stall reading found idle (an under-cap march that sets a new low is still no idle
    -- plan: admit(), ADRs 0458 and 0476), and a blow that deals nothing wounds nothing. `counters`: each red
    -- enemy's chance our counters kill it in the judged phase. A wound counts only as far as it
    -- outlasts the tile's heal (M.healed, #709): a boss on a fort regains it before it acts.
    -- -> advances, woundOnly: `woundOnly` when a wound that outlasts the heal is all it has. A
    -- kill chance on any red is a return of its own, ahead of the wound read, so a plan whose
    -- wound is all it has has no kill chance this phase (#709: admit() asks it only under the cap).
    -- The lookahead's second-phase kills are not read here: they come from sight.nextPhase, a
    -- search made for finalists after this judge, and advances() runs for every plan.
    -- a chance above M.ADVANCE_MIN, past the ulps a composed chance lands over it (M.admits)
    local function material(p) return not M.admits(p, M.ADVANCE_MIN) end
    local function advances(st, fell, counters)
        if M.tookGoal(st.took) or next(st.carry) or material(winOf(st, fell)) then
            return true, false
        end
        for _, p in pairs(counters) do
            if material(p) then return true, false end
        end
        local kills = {}
        for id in pairs(st.kill) do
            kills[id] = killOdds(st, id)
            if not st.recruits[id] and material(kills[id]) then return true, false end
        end
        for id, hp in pairs(st.enemyHp) do
            local e = byId[id]
            local needed = e and not st.recruits[id]
                and (objective == "rout" or (objective == "boss" and M.isWinBoss(e, winBoss)))
            if needed then
                -- the survivor's HP: the plan's `hp` is a mean over the kill branch too, and a
                -- kill chance up to ADVANCE_MIN did not return above, so its share is no wound
                -- either (#744: a 4% crit, else a miss, would read as a wound on the boss). Exact
                -- for one blow; a chain of blows composes its mean blow by blow and its kill
                -- whole, so there it is near, not exact. `k` < 1: a sure kill returned above
                local k = kills[id] or 0
                local left = e.hp - M.survivorDealt(e.hp, e.hp - hp, k)
                if e.hp - M.healed(healOf(e), e, left) > M.DUST then return true, true end
            end
        end
        return false, false
    end
    -- A goal's chance after the plan's blows on its recruit: our attack's (recruitHit) and our counter's
    -- (felled), each a chance the recruit is gone. The one combination a talker recruit's goal
    -- and a loose recruit's death both use (#730 fix 2, ADR 0452).
    local function sparedOf(st, felled, id, c)
        return c * (1 - (st.recruitHit[id] or 0)) * (1 - (felled and felled[id] or 0))
    end
    local function goalTerm(st, alive, felled, rows, fell)
        local pos, v = positions(st, alive), 0
        local read = turnsOn(st, pos)
        local pWin = winOf(st, fell)
        for _, g in ipairs(goals) do
            local c
            if st.took[g.id] then
                c = 1
            elseif g.kind == "objective" then
                c = pWin + (1 - pWin) * Goals.chance(g, pos, Goals.GAMMA, read)
            else
                c = chanceOf(st, g, pos, read) * (1 - pWin)
                if g.kind == "recruit" then
                    c = sparedOf(st, felled, recruitOf[g.id] or g.unitId, c)
                end
            end
            v = v + Goals.worth(g, W) * (c - before[g.id])
            if rows then
                rows[#rows + 1] = { id = g.id, kind = g.kind, gold = g.gold,
                                    worth = Goals.worth(g, W), before = before[g.id], after = c,
                                    closes = g.closes }
            end
        end
        -- an owed recruit no one may Talk yet has no goal, but its death costs what a talker
        -- recruit's does: a death's worth of the chance it is gone, by the same combination. Its
        -- reach is whole (1: nothing to reach, no one can Talk it yet), so the chance it stays is
        -- the win's discount and the blows' (#730 fix 2, ADR 0452). Paid by the judged phase and
        -- the lookahead only (`rows`): a menu's or the beam's partial score that pre-pays it
        -- prunes the plan the rank would pick (a kill that is the one admitted plan; #722's
        -- lesson). The rank orders by what the game forbids, and its forfeit already counts it
        -- A loose unit an untaken recruit goal unlocks pays the win's cost through that goal's
        -- own (1 - pWin) discount on its worth (Goals.worth counts it, ADR 0541): here only the
        -- blows, so a win is charged once. A taken goal's chance is 1, and a goal whose row is
        -- not feasible holds nothing (Goals.forfeited), so those pay here
        local viaGoal = {}
        for _, g in ipairs(rows and goals or {}) do
            if not st.took[g.id] and feasibleRow(g) then
                for _, id in ipairs(g.unlocks or {}) do viaGoal[id] = true end
            end
        end
        for _, id in ipairs(rows and sortedKeys(st.loose) or {}) do
            v = v + W.death * (sparedOf(st, felled, id, viaGoal[id] and 1 or 1 - pWin) - 1)
        end
        -- the win now rather than a turn later: one death's worth x (1 - GAMMA). With nothing
        -- left to get, a unit beside the boss whose way there is already sure would otherwise
        -- gain nothing by the kill and could idle there; it is less than any open goal's worth
        v = v + W.death * pWin * (1 - Goals.GAMMA)
        if rows then
            rows[#rows + 1] = { id = "win", kind = "win", gold = 0, worth = W.death,
                                before = Goals.GAMMA, after = pWin + (1 - pWin) * Goals.GAMMA }
        end
        return v
    end

    -- The damaging traps due at the end of this turn (sight.trapAt: fire, gas and arrow, which the
    -- game fires after the reds' and greens' phases): the hit a unit left on (x, y) takes, nil
    -- off them; and its blows (sight.trapBlows) as distributions, with the terrain heal that
    -- comes between the trap and its poison at the player's phase start (bm.c:84-87), read
    -- only where it matters. One owner for the beam's acts, the judged phase and the wear.
    local function trapAt(x, y) return sight.trapAt and sight.trapAt(x, y) or nil end
    local function trapDists(u, x, y)
        local hit = trapAt(x, y)
        if not hit then return nil end
        -- a green's poison ticks at the greens' next phase, after the second red phase the
        -- lookahead reads last: past its horizon, so only the damage is read
        if u and u.faction == "green" and hit.poison then hit = { dmg = hit.dmg } end
        local heal
        if hit.poison and sight.terrainHeal and u then
            local c = copy(u)
            c.x, c.y = x, y
            heal = sight.terrainHeal(c)
        end
        return sight.trapBlows(hit, heal, u and u.maxhp)
    end
    -- `list` with `blows` appended: as they are, or each as a strike on unit `id`
    local function withTrap(list, blows, id)
        for _, b in ipairs(blows or {}) do
            list[#list + 1] = id and { target = id, takenDist = b } or b
        end
        return list
    end

    -- what a Drop's unit set down (Bot's dropExposure) risks there, at its own HP, as the judged
    -- phase pays it: a green only where its death spoils the clear (M.greenPaid). -> its chance
    -- to die, the HP it is likely to lose, and its loss (W.win, W.death); 0s for any other act
    local function setDown(a, gone)
        local t = a.dropExposure and byId[a.targetId]
        if not t or (t.faction == "green" and not M.greenPaid(start, t, gated)) then return 0, 0, 0 end
        local die, taken = exposureRisk({ exposure = a.dropExposure,
                                          trapBlows = trapDists(t, a.dropAt.x, a.dropAt.y) },
                                        a.dropHp, gone, odds)
        return die, taken, loss(W, start, t.charId)
    end

    -- the beam's exposure term, memoised: the same act, HP and kills recur across the beam
    local risks = {}
    local function risk(a, hp, gone)
        -- the kills that change it: of the carrier's strikers and the set-down unit's
        local ids = {}
        for _, list in ipairs({ a.exposure or {}, a.dropExposure or {} }) do
            for _, s in ipairs(list) do
                if gone[s.id] then ids[#ids + 1] = s.id end
            end
        end
        -- a re-listed act (menusFor) is read on its own map: the same act there is another risk
        local k = key(a) .. "#" .. hp .. "#" .. table.concat(ids, ",") .. "#" .. (a.map or "")
        local r = risks[k]
        if not r then
            local die, taken = exposureRisk(a, hp, gone, odds)
            local dDie, dTaken, dLoss = setDown(a, gone)
            r = loss(W, start, a.unit) * die + W.taken * taken + dLoss * dDie + W.taken * dTaken
            risks[k] = r
        end
        return r
    end

    -- what score reads of an act beside the act itself: its unit's HP and cap, its target
    local function annotate(a, u)
        a.unitHp, a.unitMaxHp = u.hp, u.maxhp or u.hp
        local e = a.move and endTile(a)
        a.trapBlows = e and trapDists(u, e.x, e.y) or nil
        a.targetUnit = a.targetId and byId[a.targetId]
    end
    -- a strike's spare (#642) annotated as the menus annotate every offered act, with its
    -- counter's chance to kill (`die`, the record's): read only once a plan takes it (the spare
    -- step, a replan's rest), since most never are. Any other act is annotated already.
    local function readied(b)
        if not b.unitHp then
            annotate(b, byId[b.unitId])
            b.die = select(2, score(b, start, W, style, reads)).die or 0
        end
        return b
    end

    -- each unit's acts, its own best first (its score with what it does to the goals),
    -- PER_UNIT of them; every Visit and Chest offered,
    -- with its standing chance to die, for the run's trace (the rule's experiment).
    -- menusOf(list, opens): the menus of Bot.candidates' `list`. `opens` (the acts a plan's
    -- changes add, menusFor's): the tiles the changes freed ("x,y" -> true), every act ending on
    -- one kept past the cut as an aside is: what standing in a doorway or a dead guard's gap is
    -- worth is the unit it shields, which only the judged phase reads (#661). The board's own menus (no `opens`) also record
    -- every Visit, Chest, Talk and Seize offered.
    local offered, talks, seizable = {}, {}, false   -- every Talk and Seize the candidates offered
    local gentle = {}   -- every recruit-sparing act the board's menus offered, before the cut (best.gentle)
    local function menusOf(list, opens)
        local out = {}
        for _, c in ipairs(list) do
            local scored = {}
            for _, a in ipairs(c.acts) do
                annotate(a, c.unit)
                if not opens and (a.act == "visit" or a.act == "chest") then
                    offered[#offered + 1] = { id = a.unitId, charId = a.unit, x = a.move.x,
                                              y = a.move.y, kind = a.act,
                                              die = (exposureRisk(a, a.unitHp, {}, odds)) }
                end
                local v, fx = score(a, start, W, style, reads)
                -- the counter's chance to kill the attacker, for the record (botrun's `predicted`
                -- on a player-phase death): every attack act passes through here, mends included
                if a.act == "attack" then a.die = fx.die or 0 end
                if not opens and a.act == "talk" and a.target then talks[a.target] = true end
                if not opens and a.act == "seize" then seizable = true end
                if not opens and a.why == "gentle" then
                    gentle[#gentle + 1] = { unit = a.unitId, act = a.act, slot = a.slot,
                                            x = a.move.x, y = a.move.y, target = a.targetId }
                end
                local gone = fx.gone and { [fx.gone] = true } or {}
                -- what the act alone does to the goals: a march toward one earns nothing of its
                -- own, and ranked without this it was cut from the menu (vanilla Ch2: Eirika's
                -- walk to Ross never reached the beam, and Ross died on turn 4)
                local alone = { acts = { a }, took = {},
                                recruitHit = fx.recruitHit and { [fx.recruitHit.id] = fx.recruitHit.p } or {},
                                win = fx.win or 0, gone = gone }
                for _, k in ipairs({ fx.took or false, fx.tookBack or false }) do
                    if k then alone.took[goalKey(k)] = true end
                end
                scored[#scored + 1] = { a = a, v = v - risk(a, fx.hp, gone) + goalTerm(alone) }
                a.own = scored[#scored].v   -- the advance's tie-break
            end
            table.sort(scored, function(x, y)
                if x.v ~= y.v then return x.v > y.v end
                return key(x.a) < key(y.a)
            end)
            -- the PER_UNIT best by their own score, and every planned heal: a heal is worth
            -- nothing until a blow earlier in the plan gives it someone to restore
            local menu = {}
            for i, x in ipairs(scored) do
                local e = endTile(x.a)
                if i <= M.PER_UNIT or (x.a.act == "staff" and x.a.amount)
                        or x.a.why == "hold" or x.a.why == "retreat" or x.a.why == "careful"
                        -- a healer's march to the wounded and a wounded unit's step to a healer
                        -- (Bot.candidates, ADR 0540): the heal they make possible comes next
                        -- turn, which no act's own score reads
                        or x.a.why == "to heal" or x.a.why == "to healer"
                        -- the wait or attack that spares a recruit (Bot.candidates' "gentle",
                        -- #730): its own score never sees the forfeit it avoids, only the
                        -- judged phase
                        or x.a.why == "gentle"
                        -- what a Rescue or Drop saves or opens is the judged phase's to read, and
                        -- its own score never sees the phase; a step aside's is the teammate's
                        -- act it frees the tile for (Bot.candidates' aside), which its own score
                        -- never sees either
                        or x.a.act == "rescue" or x.a.act == "drop" or x.a.why == "aside"
                        or (opens and opens[e.x .. "," .. e.y]) then
                    menu[#menu + 1] = x.a
                end
            end
            out[#out + 1] = { unit = c.unit, acts = menu }
        end
        return out
    end
    local menus = menusOf(cands)

    -- The menus a plan's later units choose from on the board it leaves (#661, #670). Each
    -- unit's acts were listed once, on the board before anyone acts; a plan that opens a door
    -- or breaks a wall (st.opened), or kills an enemy (st.gone), frees tiles no act was listed
    -- on: in vanilla Ch8 (seed 4002) 101 plans opened (20,7) and none had a unit step into the
    -- doorway or strike past it, and no plan in ~1,300 ever moved a unit onto a tile an earlier
    -- act's kill freed. So each unit keeps its board menu, and gains the acts from the tiles the
    -- plan's changes add to its reach: read on the board with every change applied
    -- (sight.changed), and listed over those tiles alone (Bot.candidates' opts.only and
    -- opts.tiles). Only a unit whose board reach comes beside a changed tile is read at all: a
    -- freed tile is entered from one beside it. A unit's other acts keep their board exposure;
    -- the judged phase plays the changed board (ADR 0431, the cost). The read is on the board
    -- the plan's changes leave, the units it moved still on their board tiles. Once per set of
    -- changes (extend's `changeKey`) this decision;
    -- extend keeps a used unit or a taken tile out. Each added act carries its board (`map`),
    -- so the exposure memo tells it apart, and the changes it needs (`needs`), which extend
    -- holds a plan to: a mend, heal swap or assault rebuilds a plan with one act swapped. An
    -- offered replay (opts.offer) reads its acts on the fogged board, which it cannot do on the
    -- changed one (botrun's DIAG `relisted` says so), and a sight without the read (test fakes)
    -- has none: both keep the board's menus.
    local relisted = {}
    -- each re-listing's every act by its key (offeredByKey), before the PER_UNIT cut: a replan's
    -- rest (opts.rest) names acts the cut may have left out of the menus
    local relistedOffers = {}
    -- The enemies a plan's changes count dead: the reds of its `gone` (a Talk's recruit is one
    -- too, red until it joins); the board's units are looked up here for both menusFor and
    -- extend's key.
    -- the recruits a plan's acts Talk over, as a set: each joins the player on its tile
    -- (#766), off the enemy side (fx.gone) but never dead, and its tile never freed
    local function talkedIn(acts)
        local out = {}
        for _, a in ipairs(acts) do
            if a.act == "talk" then out[a.targetId] = true end
        end
        return out
    end
    -- the blue units a plan's acts load that an earlier attempt saw them load (ctx.loads, Bot's
    -- loadsOf over Timeline.joins, #849): { { charId, x, y, words, by = the acting unit's id } }
    -- in the plan's order, stood in its judged phase (sight's plan.loads); nil for none, so a
    -- plan that loads no one stages exactly the board it did before
    -- Each trigger is read once, each character stood once: a second act on one trigger loads
    -- nothing the first did not, and the game holds one unit of a character
    local function loadsIn(acts)
        local out
        local keys, chars = {}, {}
        for _, a in ipairs(next(ctx.loads or {}) and acts or {}) do
            local by = Bot.Timeline.triggerOf(a)
            local k = by and Bot.Timeline.triggerKey(by)
            for _, j in ipairs(k and not keys[k] and ctx.loads[k] or {}) do
                if not chars[j.charId] then
                    chars[j.charId] = true
                    out = out or {}
                    out[#out + 1] = { charId = j.charId, x = j.x, y = j.y, words = j.words,
                                      by = a.unitId }
                end
            end
            if k then keys[k] = true end
        end
        return out
    end
    local function deadReds(gone, acts)
        local out, talked = {}, talkedIn(acts)
        for id in pairs(gone) do
            if byId[id] and byId[id].faction == "red" and not talked[id] then out[id] = true end
        end
        return out
    end
    -- A plan's change set as one key: its doors and walls, then its dead reds; nil for none.
    -- extend keeps it (`changeKey`) as it adds either, so menusFor never rebuilds it per state.
    local function changeKeyOf(opened, gone, acts)
        local dead = deadReds(gone, acts)
        if next(opened) == nil and next(dead) == nil then return nil end
        return table.concat(sortedKeys(opened), ";") .. "|" .. table.concat(sortedKeys(dead), ";")
    end
    -- What a plan's doors and walls (`opened`) change: `changed`, each one's whole change where
    -- the sight says (sight.mapChange: a gate two tiles deep), else its own tile; `terrainAfter`,
    -- the terrain each tile of a change takes (the roof read, Board.unroofed). The one read
    -- menusFor's re-listing and the plan's `brings` share.
    local function changeOf(opened)
        local changed, terrainAfter = {}, {}
        for k in pairs(opened) do
            changed[k] = true
            local x, y = k:match("^(%d+),(%d+)$")
            for _, t in ipairs(sight.mapChange and sight.mapChange(tonumber(x), tonumber(y)) or {}) do
                changed[t.x .. "," .. t.y] = true
                terrainAfter[t.x .. "," .. t.y] = t.terrain
            end
        end
        return changed, terrainAfter
    end
    -- Board unit `u` as a plan's changes leave it (`terrainAfter`, changeOf's): a unit hidden under
    -- a roof the change removes is on the field (TriggerMapChange's UpdateRoofedUnits:
    -- Board.unroofed, as sight.unroof applies it in the judged phase), a copy; else `u` itself.
    -- Second answer: whether the change brought it out.
    local function leftBy(u, terrainAfter)
        local out = u.onMap and Board.unroofed(u.state, terrainAfter[u.x .. "," .. u.y])
        if not out then return u, false end
        u = copy(u)
        u.state, u.onField = out, Board.onFieldState(out, u.x, u.y)
        return u, true
    end
    local function menusFor(st)
        if offer or not sight.changed or not st.changeKey then return menus end
        local mk = st.changeKey
        if relisted[mk] then return relisted[mk] end
        local gone = deadReds(st.gone, st.acts)
        -- the changed tiles (changeOf) and each dead enemy's (a dead enemy's tile is no map
        -- change: no terrain of its own)
        local changed, terrainAfter = changeOf(st.opened)
        for id in pairs(gone) do changed[byId[id].x .. "," .. byId[id].y] = true end
        -- each unit's board reach, and whether it comes beside a changed tile
        local shut, near = {}, {}
        for _, m in ipairs(menus) do
            local u = m.unit
            local set = { [u.x .. "," .. u.y] = true }
            for _, t in ipairs((ctx.reaches or {})[u.id] or {}) do set[t.x .. "," .. t.y] = true end
            shut[u.id] = set
            for k in pairs(set) do
                local x, y = k:match("^(%d+),(%d+)$")
                x, y = tonumber(x), tonumber(y)
                if changed[k] or changed[(x + 1) .. "," .. y] or changed[(x - 1) .. "," .. y]
                        or changed[x .. "," .. (y + 1)] or changed[x .. "," .. (y - 1)] then
                    near[#near + 1] = u
                    break
                end
            end
        end
        local list = {}
        if #near > 0 then
            -- the board the read is on: the dead gone. The units the plan already moved stay on
            -- their board tiles (ADR 0431: an ally never blocks a march, extend rejects a tile
            -- the plan filled, and the judged phase stages every moved unit where the plan puts
            -- it, so the stale tiles only order a unit's new acts for the PER_UNIT cut)
            -- A unit hidden under a roof the plan's change removes is on the field on that board
            -- (TriggerMapChange's UpdateRoofedUnits: Board.unroofed, as sight.unroof applies it):
            -- the units a door's room holds are targets for the acts past it (#766: vanilla
            -- Ch14's (22,17) door; the one try that recruited Rennac struck the squad it revealed
            -- on the door's own turn)
            local b = {}
            for k, v in pairs(board) do b[k] = v end
            b.units = {}
            for _, u in ipairs(board.units) do
                if not gone[u.id] then b.units[#b.units + 1] = (leftBy(u, terrainAfter)) end
            end
            -- what each act of this read needs of the plan: all of its changes
            local needs = { opened = copy(st.opened), gone = gone }
            list = sight.changed({ opened = st.opened, gone = gone }, function()
                local only, tiles, any = {}, {}, false
                for _, u in ipairs(near) do
                    for _, t in ipairs(sight.reach(u, true) or {}) do
                        local k = t.x .. "," .. t.y
                        if not shut[u.id][k] then
                            tiles[u.id] = tiles[u.id] or {}
                            tiles[u.id][k], only[u.id], any = true, true, true
                        end
                    end
                end
                if not any then return {} end
                local o = {}
                for k, v in pairs(opts or {}) do o[k] = v end
                o.only, o.tiles = only, tiles
                o.talks = ctx.talks   -- the board's Talk memo (Bot.candidates)
                local out = Bot.candidates(b, sight, style, o)
                -- an act whose own tile is a new one (a Vulnerary in place is the board's); it
                -- and its spares carry the board they were read on (`map`, the exposure memo's)
                -- and what they need of the plan (`needs`, extend's)
                for _, c in ipairs(out) do
                    local kept = {}
                    for _, a in ipairs(c.acts) do
                        if tiles[c.unit.id][a.move.x .. "," .. a.move.y] then
                            a.map, a.needs = mk, needs
                            for _, sp in ipairs(a.spares or {}) do sp.map, sp.needs = mk, needs end
                            kept[#kept + 1] = a
                        end
                    end
                    c.acts = kept
                end
                return out
            end)
        end
        local added = {}
        for _, m in ipairs(menusOf(list, changed)) do added[m.unit.id] = m.acts end
        local out = {}
        for _, m in ipairs(menus) do
            local more = added[m.unit.id]
            if more and #more > 0 then
                local acts = {}
                for i, a in ipairs(m.acts) do acts[i] = a end
                for _, a in ipairs(more) do acts[#acts + 1] = a end
                out[#out + 1] = { unit = m.unit, acts = acts }
            else
                out[#out + 1] = m
            end
        end
        relisted[mk], relistedOffers[mk] = out, offeredByKey(list)
        return out
    end

    -- `st` with `a` (unit `uid`'s act) added, the board the plan leaves updated; nil when the
    -- act cannot follow the plan (its tile taken, its target gone, a heal on a moved unit or
    -- on no one hurt)
    -- Whether the plan holds every change a re-listed act (menusFor) was read on: its doors and
    -- walls open, its enemies dead. A mend, heal swap or assault rebuilds a plan with one act
    -- swapped; a doorway act whose door was swapped out must not follow.
    local function holds(st, needs)
        for k in pairs(needs.opened) do
            if not st.opened[k] then return false end
        end
        for id in pairs(needs.gone) do
            if not st.gone[id] then return false end
        end
        return true
    end

    -- An act on an ally's tile (its `vacate`) brings that ally's move off it, as a player moves
    -- the ally first: its best act by its own score (a.own) that ends on neither tile the act
    -- needs. Without it the act waited for some other part of the plan to move the ally first,
    -- and nothing did: vanilla Ch14 s4003 (#766, `r766f`), Colm and Innes were offered the
    -- (17,2) door from (18,1) and (17,1) for nine turns, the allies who stood there held, no
    -- plan judged held the door, and the board repeated until the run was cut. One step deep:
    -- the ally's own move is not given an ally's in turn.
    local candById
    -- each unit's candidates by its id (stepAside's ally, the heal swap's unit), built once
    local function candOf(id)
        if not candById then
            candById = {}
            for _, c in ipairs(cands) do candById[c.unit.id] = c end
        end
        return candById[id]
    end
    local function stepAside(st, a, extendFn)
        local c = candOf(a.vacate)
        if not c then return nil end
        local need, at = a.move.x .. "," .. a.move.y, endTile(a)
        local order = {}
        for _, b in ipairs(c.acts) do
            local e = endTile(b)
            local tile = e.x .. "," .. e.y
            if tile ~= need and tile ~= at.x .. "," .. at.y
                    and b.move.x .. "," .. b.move.y ~= need then
                order[#order + 1] = b
            end
        end
        table.sort(order, betterOwn)
        for _, b in ipairs(order) do
            local n = extendFn(st, b, a.vacate, true)   -- one step deep
            if n then return n end
        end
        return nil
    end

    -- Dance (Nicolas, 2026-12-08, army-growth): a unit whose class refreshes (ctx.dancers, the
    -- game's CA_DANCE | CA_PLAY) may, as its act, refresh an adjacent ally that has acted, which
    -- then acts again from where it stands. Where `id` stands as plan `st` leaves it: the end
    -- tile of its last act, else its board tile when it has acted already, else nil (it can
    -- still act: nothing to refresh)
    local AGAIN = 0x400   -- a second act's place in st.used, apart from the unit's first
    local function finalTile(st, id)
        local at
        for _, x in ipairs(st.acts) do
            if x.unitId == id then at = endTile(x) end
        end
        local u = byId[id]
        return at or (u and u.acted and { x = u.x, y = u.y }) or nil
    end
    local function dancesOn(st, a)
        local at = not st.refreshed[a.targetId] and finalTile(st, a.targetId)
        return at and Board.distance(a.move.x, a.move.y, at.x, at.y) == 1 or false
    end
    -- `exact`: the act alone, never the ally's step aside: a replay of acts a plan already
    -- holds (complete, rebuild, the mends, the kept rest, the fog reorder) puts back the moves it
    -- had, and an aside there would silently swap an ally's own act for another
    local extend
    extend = function(st, a, uid, exact)
        -- a refreshed unit's second act holds its own place in `used` (the unit's first holds its
        -- own); `who` is the unit whose HP, wear and counter it is
        local who = uid
        if a.again then uid = uid + AGAIN end
        if a.vacate and not st.used[a.vacate] and not exact and not st.used[uid] then
            st = stepAside(st, a, extend) or st
        end
        -- the tile it ends on (a Canto move's), which the plan then holds; the act's own tile
        -- must be free too, when it moves on from it
        local at = endTile(a)
        local tile = at.x .. "," .. at.y
        if st.used[uid] or st.tiles[tile] or st.tiles[a.move.x .. "," .. a.move.y]
                or (a.targetId and st.gone[a.targetId])
                or (a.needs and not holds(st, a.needs))
                -- a Dance on an ally that has acted and stands beside the dancer; the second act
                -- of a unit no Dance has refreshed is no act
                or (a.act == "dance" and not dancesOn(st, a))
                -- a Summon onto a tile the plan has filled (a unit ends there, or a Phantom)
                or (a.act == "summon" and st.tiles[a.summonAt.x .. "," .. a.summonAt.y])
                or (a.again and not st.refreshed[who])
                or (a.act == "staff" and moved(st, a.targetId))
                -- an ally's tile, until the plan has moved that ally off it
                or (a.vacate and not st.used[a.vacate])
                -- a Rescue of a unit already carried; a Drop of one this unit does not carry,
                -- or onto a tile the plan has filled
                or (a.act == "rescue" and st.carry[a.targetId])
                or (a.act == "drop" and (not st.carry[a.targetId]
                    or st.carry[a.targetId].by ~= uid
                    or st.tiles[a.dropAt.x .. "," .. a.dropAt.y])) then
            return nil
        end
        local v, fx = score(a, st, W, style, reads)
        if fx.blocked then return nil end
        local n = { base = st.base + v, trained = (st.trained or 0) + (fx.trained or 0),
                    acts = copy(st.acts), expect = copy(st.expect),
                    used = copy(st.used), tiles = copy(st.tiles), gone = copy(st.gone),
                    enemyHp = copy(st.enemyHp), hp = copy(st.hp), took = copy(st.took),
                    recruitHit = copy(st.recruitHit), win = st.win, bossWant = st.bossWant,
                    fought = copy(st.fought), healed = copy(st.healed), walls = copy(st.walls),
                    opened = copy(st.opened), refreshed = copy(st.refreshed),
                    summons = copy(st.summons), phantoms = st.phantoms,
                    objective = objective, winBoss = winBoss,
                    recruits = st.recruits, loose = st.loose, loots = st.loots,
                    gameOver = st.gameOver,
                    kill = copy(st.kill), carry = copy(st.carry), wear = copy(st.wear),
                    redWear = copy(st.redWear), changeKey = st.changeKey, healOf = st.healOf,
                    forgoneOf = st.forgoneOf }
        n.acts[#n.acts + 1] = a
        -- what the board should show after it (M.surprise): a Talk or a kill takes its target
        -- off the enemy side (score's fx.gone)
        n.expect[#n.acts] = { hp = fx.hp, gone = fx.gone, opened = fx.opened,
                              targetHp = fx.enemyHp and fx.enemyHp.hp, heals = fx.heals }
        n.used[uid], n.tiles[tile] = true, true
        n.hp[who] = fx.hp
        -- the refreshed ally leaves the tile its act ended on to act again from it: free for its
        -- second act, which holds the tile it ends on
        if fx.refresh then
            n.refreshed[fx.refresh] = true
            local at0 = finalTile(st, fx.refresh)
            if at0 then n.tiles[at0.x .. "," .. at0.y] = nil end
        end
        -- the Phantom's tile is filled for the plan's later acts: a unit that ends there would
        -- stand on it (extend's own tile test holds it)
        if fx.summon then
            n.summons[#n.summons + 1] = fx.summon
            n.tiles[fx.summon.x .. "," .. fx.summon.y] = true
        end
        if fx.gone then n.gone[fx.gone] = true end
        if fx.enemyHp then n.enemyHp[fx.enemyHp.id] = fx.enemyHp.hp end
        if fx.kill then
            local blows = copy(n.kill[fx.kill.id] or {})
            blows[#blows + 1] = fx.kill.dist
            n.kill[fx.kill.id] = blows
        end
        if fx.heals then
            n.healed[fx.heals.id] = (n.healed[fx.heals.id] or 0)
                + fx.heals.hp - (st.hp[fx.heals.id] or (byId[fx.heals.id] or {}).hp or fx.heals.hp)
            n.hp[fx.heals.id] = fx.heals.hp
        end
        -- the counter it drew, as one record: its blows (a chain), the chance it kills, and
        -- the exchange's pairs when the game gave them
        if fx.counter then
            n.fought[who] = { back = fx.counter, die = fx.die, exchange = fx.exchange }
        end
        if fx.took then n.took[goalKey(fx.took)] = true end
        if fx.tookBack then n.took[goalKey(fx.tookBack)] = true end
        if fx.recruitHit then
            n.recruitHit[fx.recruitHit.id] = math.max(n.recruitHit[fx.recruitHit.id] or 0,
                                                     fx.recruitHit.p)
        end
        if fx.win then n.win = math.max(n.win, fx.win) end
        if fx.wall then n.walls[fx.wall.at] = fx.wall.hp end
        if fx.wear then n.wear[who] = fx.wear end
        if fx.redWear and fx.redWear.uses > 0 then
            local slots = copy(n.redWear[fx.redWear.id] or {})
            slots[fx.redWear.slot] = (slots[fx.redWear.slot] or 0) + fx.redWear.uses
            n.redWear[fx.redWear.id] = slots
        end
        if fx.opened then n.opened[fx.opened] = true end
        -- the change set's key, kept as either grows (menusFor's memo reads it)
        if fx.opened or fx.gone then n.changeKey = changeKeyOf(n.opened, n.gone, n.acts) end
        if fx.carry then n.carry[fx.carry.id] = { by = fx.carry.by } end
        if fx.drop then
            n.carry[fx.drop.id] = { x = fx.drop.x, y = fx.drop.y }
            n.tiles[fx.drop.x .. "," .. fx.drop.y] = true
        end
        -- every moved unit's exposure, again: a later kill or heal in the plan changes an
        -- earlier unit's
        n.score = n.base + goalTerm(n)
        -- a refreshed unit ends where its second act leaves it: the tile its first act ended on
        -- holds no risk of its own
        local again = {}
        for _, x in ipairs(n.acts) do
            if x.again then again[x.unitId] = true end
        end
        for _, x in ipairs(n.acts) do
            if x.again or not again[x.unitId] then
                n.score = n.score - risk(x, n.hp[x.unitId] or x.unitHp, n.gone)
            end
        end
        return n
    end

    -- The second acts of unit `x` refreshed where it stands on `tile`: the acts Bot.candidates
    -- lists for it on a board with it there, unacted (a re-listing, as menusFor's), cut as every
    -- menu is. Its trade and supply are left out: they read the board's bags and convoy, which
    -- the plan's earlier acts have changed. One read per unit and tile, this decision.
    local secondMemo = {}
    local function secondActs(x, tile)
        local k = x.id .. "@" .. tile.x .. "," .. tile.y
        if secondMemo[k] then return secondMemo[k] end
        local out = {}
        secondMemo[k] = out
        local b = {}
        for kk, v in pairs(board) do b[kk] = v end
        b.units = {}
        for _, u in ipairs(board.units) do
            if u.id == x.id then
                u = copy(u)
                u.x, u.y, u.acted = tile.x, tile.y, false
            end
            b.units[#b.units + 1] = u
        end
        local o = copy(opts or {})
        o.only, o.tiles, o.talks = { [x.id] = true }, nil, ctx.talks
        for _, m in ipairs(menusOf(Bot.candidates(b, sight, style, o), {})) do
            for _, a in ipairs(m.acts) do
                if a.act ~= "trade" and a.act ~= "supply" and a.act ~= "dance" then
                    a.again, a.map = true, "dance:" .. k
                    for _, sp in ipairs(a.spares or {}) do sp.again, sp.map = true, a.map end
                    out[#out + 1] = a
                end
            end
        end
        return out
    end
    -- The Dances of dancer `dm` on plan `st`: for each ally that has acted (in the plan, or on
    -- the board) and is not stone, each tile beside it the dancer may end on, joined to a second
    -- act of that ally. The pair is one step of the beam: a Dance with no act after it buys
    -- nothing.
    local danceMemo = {}
    local function dancePairs(st, dm)
        local out = {}
        for _, x in ipairs(ctx.blues) do
            -- a stone ally is never listed (Board.statusStone)
            local at = x.id ~= dm.id and x.onField and not x.dead and not x.carriedBy
                and not x.stone and not st.refreshed[x.id] and finalTile(st, x.id)
            if at then
                local k = dm.id .. ">" .. x.id .. "@" .. at.x .. "," .. at.y
                local dances = danceMemo[k]
                if not dances then
                    dances = Bot.danceActs(ctx, dm, x, at)
                    for _, d in ipairs(dances) do annotate(d, dm) end
                    danceMemo[k] = dances
                end
                for _, d in ipairs(dances) do
                    local n1 = extend(st, d, dm.id)
                    for _, b in ipairs(n1 and secondActs(x, at) or {}) do
                        local n2 = extend(n1, b, x.id)
                        if n2 then out[#out + 1] = n2 end
                    end
                end
            end
        end
        return out
    end

    -- The ledger goals no act on this board takes yet (`unoffered`): a Talk tile an enemy
    -- stands on, a recruit a roof hides (its remembered row, "recruit:arrival:<charId>"), a
    -- chest behind a door. The act that takes one is offered only on the board a plan's kills
    -- and doors leave (menusFor's re-listing); M.trim keeps a place for the plan that opens it.
    local unoffered = {}
    do
        local now = {}
        for _, c in ipairs(cands) do
            for _, x in ipairs(c.acts) do
                local id = takesGoal(x)
                if id then now[id] = true end
            end
        end
        -- only the kinds an act takes (takes): a reward's or a loot's row has no act to open
        local kinds = { recruit = true, visit = true, chest = true }
        for _, r in ipairs(ledger) do
            if kinds[r.kind] and not now[r.id] then unoffered[r.id], unoffered[0] = true, true end
        end
    end
    -- the unoffered goal `a` takes, or nil
    local function unofferedOf(a)
        local id = takesGoal(a)
        return id and unoffered[id] and id or nil
    end
    -- the unoffered goal plan `st`'s change offers an act for, read once per board
    local opensOf = {}
    local function opens(st)
        local mk = st.changeKey
        if not unoffered[0] or not mk then return nil end
        if opensOf[mk] == nil then
            opensOf[mk] = false
            menusFor(st)
            local ids = {}
            for _, o in pairs(relistedOffers[mk] or {}) do
                local id = unofferedOf(o.a)
                if id then ids[#ids + 1] = id end
            end
            table.sort(ids)
            opensOf[mk] = ids[1] or false
        end
        return opensOf[mk] or nil
    end

    -- the beam: every depth, each plan extended by one more unit's act
    local beam = { start }
    for _ = 1, #menus do
        local nxt, seenSig = {}, {}
        for _, st in ipairs(beam) do
            local menusNow, placed = menusFor(st), true
            for _, m in ipairs(menusNow) do placed = placed and st.used[m.unit.id] == true end
            -- a plan whose every unit is placed already (an ally's step aside placed two in one
            -- depth, ADR 0469) goes on as it is: it would extend to nothing at the last depth
            -- and lose its place to plans one act behind it
            if placed then
                local sig = actsKey(st.acts)
                if not seenSig[sig] then seenSig[sig] = true; nxt[#nxt + 1] = st end
            end
            for _, m in ipairs(placed and {} or menusNow) do
                local grown = {}
                for _, a in ipairs(m.acts) do grown[#grown + 1] = extend(st, a, m.unit.id) or nil end
                -- a dancer's act may be a Dance, joined to the refreshed ally's second act
                if ctx.dancers and ctx.dancers[m.unit.id] and not st.used[m.unit.id] and not offer then
                    for _, n in ipairs(dancePairs(st, m.unit)) do grown[#grown + 1] = n end
                end
                for _, n in ipairs(grown) do
                    local sig = actsKey(n.acts)
                    if not seenSig[sig] then
                        seenSig[sig] = true
                        nxt[#nxt + 1] = n
                    end
                end
            end
        end
        if #nxt == 0 then break end
        table.sort(nxt, function(x, y)
            if x.score ~= y.score then return x.score > y.score end
            return key(x.acts[1]) < key(y.acts[1])
        end)
        beam = M.trim(nxt, M.BEAM, unoffered[0] and opens or nil)
    end

    -- `st` with every unit it does not move holding: its safest hold tile still free
    local function complete(st)
        for _, c in ipairs(cands) do
            if not st.used[c.unit.id] then
                for _, a in ipairs(c.acts) do
                    local n = a.why == "hold" and extend(st, a, c.unit.id, true)
                    if n then st = n break end
                end
            end
        end
        return st
    end

    -- `st` with `acts` added in order, each where it still fits, as the mend keeps the rest of a
    -- plan. `choose(x, st)` (optional) returns false to leave x out, or an act to try in x's
    -- place first, x itself when that one no longer fits.
    local function rebuild(st, acts, choose)
        for _, x in ipairs(acts) do
            local y = choose and choose(x, st)
            if y ~= false then
                st = (y and extend(st, y, y.unitId, true)) or extend(st, x, x.unitId, true) or st
            end
        end
        return st
    end

    -- The assault (Nicolas, 2026-10-28): on a Defeat Boss map, every unit that can strike the
    -- boss this phase does, the heaviest expected blow first, until the plan counts it dead. On
    -- a Seize map, the enemy holding the seize tile (M.throne) is that boss.
    -- One unit's strike alone rarely beats holding -- the counter, then the boss's own phase
    -- -- so the beam cuts it, and the combination is never tried; this plan is that
    -- combination, and the judge weighs it like any other. While too few units reach the boss
    -- it judges badly, and holding out of reach wins: the rounds of no combat while backup
    -- arrives.
    -- Only a striker that deals damage is seated (#641): a blow that cannot hurt the boss buys
    -- its counter and nothing else (vanilla E_20: three javelins and hand axes on Morva, charId
    -- 0x41, each a whole death in every plan). When the strikers do not count the boss dead
    -- this phase, the bait is judged beside it: the heaviest striker waits, holding that
    -- strike's weapon, on the first of its strike tiles (heaviest first) the boss is read to
    -- strike and its counter to hurt (Bot.baitAt), the rest holding, so the boss's own strike
    -- meets the counter and the next turn finishes it (the lookahead's win, M.secondRead). It is
    -- one more plan for the rank: no ban and no weight beyond its outcomes (ADR 0396). The boss
    -- is the enemy whose death ends the chapter (M.endsIn), or the throne's holder.
    -- On a Rout every red is the win's, so the reds the game marks a boss (CA_BOSS, which the
    -- AI keeps on their tile) are each an assault's boss before they are the last: vanilla
    -- Ch15 (a Rout, `DefeatAll`) ended on Valter and Caellach on forts, and with two left
    -- neither ended the chapter, so no assault was built and the army stood beside them.
    -- Every match is a boss, where the last listed was before: a Defeat Boss goal whose boss has
    -- no row ends on any CA_BOSS (M.isWinBoss), so each is the win. Sorted by id so the finals'
    -- order, and a tie between two assaults, is the same every run.
    -- -> the bosses to assault, by id
    local function bosses()
        local out, throne, ends = {}, M.throne(sight.objective, ctx.enemies), endsIn(start)
        for _, e in ipairs(ctx.enemies) do
            if ends(e.id) or e.id == throne or (objective == "rout" and e.isBoss) then
                out[#out + 1] = e
            end
        end
        table.sort(out, function(x, y) return x.id < y.id end)
        return out
    end
    -- -> the assault on `boss` (nil with fewer than two strikers: one is a plan the beam has),
    -- the bait (nil when the strike counts the boss dead, or no tile offers it, or `without`
    -- is given). `without` (optional): unit ids left out of the strikers (the reseat, below)
    local function assault(boss, without)
        local strikers = {}
        for _, c in ipairs(cands) do
            local opts = {}
            for _, a in ipairs((without and without[c.unit.id]) and {} or c.acts) do
                if a.act == "attack" and a.targetId == boss.id and a.f then
                    local kill, dealt = odds({ a.f.dealt }, boss.hp)
                    if dealt > M.DUST then opts[#opts + 1] = { a = a, dealt = dealt, kill = kill } end
                end
            end
            table.sort(opts, function(x, y)
                if x.dealt ~= y.dealt then return x.dealt > y.dealt end
                return key(x.a) < key(y.a)
            end)
            if #opts > 0 then strikers[#strikers + 1] = { uid = c.unit.id, opts = opts } end
        end
        if #strikers == 0 then return nil end
        table.sort(strikers, function(x, y)
            if x.opts[1].dealt ~= y.opts[1].dealt then return x.opts[1].dealt > y.opts[1].dealt end
            return x.uid < y.uid
        end)
        local plan, dead
        if #strikers == 1 then
            -- no assault to build: whether the lone strike counts the boss dead is its own
            -- kill chance, as extend reads it (score's fx.gone)
            for _, o in ipairs(strikers[1].opts) do dead = dead or o.kill >= M.GONE end
        else
            -- each tile's takers; a striker takes, of its heaviest blows, the tile the fewest
            -- of those after it could use -- a 1-2 range unit leaves the boss's side to the melee
            local takers = {}
            for i, sk in ipairs(strikers) do
                for _, o in ipairs(sk.opts) do
                    local t = o.a.move.x .. "," .. o.a.move.y
                    takers[t] = takers[t] or {}
                    takers[t][i] = true
                end
            end
            local function contention(t, after)
                local n = 0
                for j in pairs(takers[t]) do
                    if j > after then n = n + 1 end
                end
                return n
            end
            for i, sk in ipairs(strikers) do
                local c = {}
                for _, o in ipairs(sk.opts) do c[o] = contention(o.a.move.x .. "," .. o.a.move.y, i) end
                table.sort(sk.opts, function(x, y)
                    if x.dealt ~= y.dealt then return x.dealt > y.dealt end
                    if c[x] ~= c[y] then return c[x] < c[y] end
                    return key(x.a) < key(y.a)
                end)
            end
            local st = start
            for _, sk in ipairs(strikers) do
                if st.gone[boss.id] then break end
                for _, o in ipairs(sk.opts) do
                    local n = extend(st, o.a, sk.uid)
                    if n then st = n break end
                end
            end
            plan, dead = complete(st), st.gone[boss.id]
        end
        local bait
        local heavy = strikers[1]
        local u = byId[heavy.uid]
        for _, o in ipairs((not dead and u and Bot.baitAt and not without) and heavy.opts or {}) do
            local w = Bot.baitAt(ctx, u, boss, o.a.move, o.a.slot)
            if w then
                w.why = "bait"
                annotate(w, u)
                bait = extend(start, w, u.id)
                if bait then break end
            end
        end
        return plan, bait
    end

    -- The advance (FR-016): each unit in turn takes the act that gains it the most turns toward
    -- its goal, of those whose standing chance to die is within the cap (the better by its own
    -- score on a tie: a Visit before a wait on the same tile). The beam orders partial plans by
    -- the judged score, where a House worth a few points never pays for the steps away from the
    -- gate, so no plan it kept had the lord walk there (Manchego Stars ch01: four plans judged,
    -- each with him waiting, and the run stuck); the rank puts progress first, but picks only among
    -- the plans judged. nil when no unit gains ground, or when the beam already has this plan.
    local function advance(have)
        local st, moved = start, false
        -- each unit's acts that gain ground, the most first: one a tile still taken refuses
        -- (extend) gives way to the next. A unit refused every one is tried again once the
        -- others have moved: the tile it wants may be one they vacate
        local waiting = {}
        for _, c in ipairs(cands) do
            local goal, ranked = goalOf[c.unit.id], {}
            for _, a in ipairs(goal and c.acts or {}) do
                local t = turnsTo(c.unit, goal.tile, endTile(a), goal.beside)
                if t and goal.turns - t > M.DUST
                    and M.admits((exposureRisk(a, a.unitHp, {}, odds)), capOf(c.unit.charId))
                    -- and a Drop's unit set down within it too
                    and M.admits((setDown(a, {})), cap) then
                    ranked[#ranked + 1] = { a = a, g = goal.turns - t }
                end
            end
            table.sort(ranked, function(x, y)
                if math.abs(x.g - y.g) > M.DUST then return x.g > y.g end
                return betterOwn(x.a, y.a)
            end)
            if #ranked > 0 then waiting[#waiting + 1] = { uid = c.unit.id, ranked = ranked } end
        end
        repeat
            local placed, left = false, {}
            for _, w in ipairs(waiting) do
                local n
                for _, r in ipairs(w.ranked) do
                    n = extend(st, r.a, w.uid)
                    if n then break end
                end
                if n then st, moved, placed = n, true, true else left[#left + 1] = w end
            end
            waiting = left
        until not placed or #waiting == 0
        if not moved then return nil end
        st = complete(st)
        if have[planKey(st)] then return nil end
        return st
    end

    -- whether a plan changes the board: any act but a wait on the unit's own tile
    local function changes(st)
        for _, a in ipairs(st.acts) do
            local u = byId[a.unitId]
            if a.act ~= "wait" or not u or a.move.x ~= u.x or a.move.y ~= u.y then return true end
        end
        return false
    end

    -- judge one complete plan against the enemy phase the AI would play
    -- The fog read (Bot.fogRead, ADR 0529): each unit's chance to die to the strikes of the
    -- unseen reds the chapter placed or brought on, each by the chance it is in reach. It joins
    -- the unit's death in the phase (protect, below), so the cap reads it, and orders the best
    -- plan's acts (below).
    local fog = offer and Bot.fogRead(board, sight, opts and opts.seen) or ctx.fogRead()
    local fogDie = fog.die
    -- what this call costs, over every plan it judges: the enemy phases judged, and the
    -- uncertain kills left to the likeliest way past BRANCH (never silent)
    local cost = { phases = 0, averaged = 0, unsplit = 0, floored = 0, unjoined = 0, unloaded = 0,
                   probes = 0, probe_max = 0, unprobed = 0, probe_full = 0,   -- sight's hit probes (ADR 0526)
                   area_positional = 0, area_truncated = 0,
                   look = { decisions = 1, triggered = 0, remembered = 0, remembered_calls = 0,
                            extended = 0, skipped_budget = 0,
                            calls = 0, cpu_s = 0, wear = 0, wear_cpu_s = 0, wear_skipped = 0 } }
    -- a green unit's death is paid at a player unit's price (ADR 0381: vanilla Ch2's Ross, a
    -- Talk recruit, killed on turn 2 in every style while only blue deaths were paid), though
    -- only an escort or a green the ending tests spoils the clean clear (#788). No plan moves
    -- one: it meets the phase where it stands
    local greens = {}
    -- A carried green is one too (board's carriedBy): carried it meets no strike, and a plan
    -- that drops it meets the phase on its drop tile
    for _, u in ipairs(board.units) do
        if u.faction == "green" and not u.dead and (u.onField or u.carriedBy) then
            greens[#greens + 1] = u
        end
    end
    -- Whether healer `q` (a plan's entry: unit, x, y), from where the plan leaves it, can stand
    -- within reach `r` of `p`'s tile next turn (one of its staves' own reach): Bot.healerReaches,
    -- the one read of it, memoised for the decision (`healReach`).
    local healReach = {}
    local function healsNext(q, p, r)
        return Bot.healerReaches(sight, board.map, q.unit, { x = q.x, y = q.y }, p, r, healReach)
    end
    -- Whether a plan not advancing the level is inadmissible (ADR 0439): opts.idle, the bot's own
    -- stall reading (botrun's GOAL_QUIET), and at least one plan judged that advances. With none,
    -- every plan ties on `idle`, so it stays off. Set by pick(), which re-admits every plan judged
    -- when it moves.
    local idleOn = false
    -- Whether a plan advances the level for the idle rule: under the death-risk cap any
    -- advance counts; over it, a wound that only outlasts the heal does not (#709, ADR 0441: a
    -- seven-unit assault netting 1 HP on a fort boss, max_die 0.999, outranked every hold). Read
    -- off the cap's own excess (`st.capExceed`), which admit() sets before this is asked.
    local function advancing(st)
        return st.advances and (not st.woundOnly or st.capExceed == 0)
    end
    -- the goals' readings on the board plan `st` leaves (nearOn), read once per plan
    local function nearOf(st)
        if not st.nearRead then
            local pos = positions(st)
            st.nearRead = nearOn(turnsOn(st, pos), pos)
        end
        return st.nearRead
    end
    -- The rank's admission (FR-009 to FR-011): each protected unit's death chance against its
    -- cap. admit() runs once the phase is judged, again after the wear, the idle rule and the
    -- lookahead. Its stages (ADR 0517, amending ADR 0515; stage 3 ADR 0529, below at restage()):
    -- stage 1 reads the next enemy
    -- phase and the wear (`pr.capWear`, ADRs 0421, 0495), stage 2 the next phase alone
    -- (`pr.capDie`, set on the first call with `pr.first` and the rank's `first_*`; ADR 0515,
    -- amending ADRs 0470, 0421 and 0495). A unit a retry remembers losing has either read
    -- over both phases once the lookahead reaches it (ADR 0514).
    -- - The lookahead's second phase was never the cap's (ADR 0470): over 300 stored runs its
    --   readings of 0.05 or more summed to 345 deaths where 54 units died.
    -- - The wear no longer is. On vanilla Ch19 the next phase's reading came true (read 0.50,
    --   47% died; read 0.90, 90%), while the wear's three phases read about 2.5 times too high
    --   (read 0.9, 36% died within them): the army moves, heals and kills between them.
    --   Stage 2 runs only where no plan passes stage 1, so a chapter stage 1 would leave with
    --   no plan still moves (ADR 0515); both still count in the over-cap numbers after the
    --   next phase's own (`first_*`).
    local capDieOf = Board.capDie
    -- Admission has two stages, one per decision (ADR 0517, amending ADR 0515): stage 1 reads the
    -- wear too (Board.capDieWear, as before ADR 0515); only when no plan judged passes it does
    -- stage 2 read the next phase alone (capDieOf, ADR 0515's rule). `stage` is the decision's:
    -- restage() moves it, and admit() sets each rank's `admitted` by it, keeping both stages'
    -- verdicts (`admitted1`, `admitted2`) so a move needs no new judging.
    local stage = 1
    -- the death a protected unit's admission reads at the decision's stage
    local function readOf(pr)
        if stage == 1 then return Board.capDieWear(pr) end
        if stage == 3 then return Board.capDieFree(pr) end
        return capDieOf(pr)
    end
    -- sets what the decision's stage reads off a plan's kept verdicts (admit() made them)
    local function settle(st)
        local v = st.stages[stage]
        st.capExceed, st.rank.idle, st.rank.admitted = v.capExceed, v.idle and 1 or 0, v.admitted
    end
    local function admit(st)
        local rank = st.rank
        local firstCall = rank.first_game_over == nil
        if firstCall then rank.first_game_over = rank.game_over end
        rank.max_exceed, rank.sum_exceed, rank.max_die, rank.sum_die = 0, 0, 0, 0
        local under1, under2, capExceed1, capExceed2 = true, true, 0, 0
        local under3, capExceed3 = true, 0
        for _, pr in ipairs(st.protected) do
            -- the next phase's reading is kept (ADR 0515): the wear and the lookahead raise
            -- `pr.die` after this call, never `capDie`; stage 1's, `capWear`, follows the wear
            if firstCall then pr.first, pr.capDie = pr.die, pr.die end
            local pcap = capOf(pr.charId)
            local over = M.admits(pr.die, pcap) and 0 or pr.die - pcap
            local capDie = capDieOf(pr)
            local capOver = M.admits(capDie, pcap) and 0 or capDie - pcap
            local wearDie = Board.capDieWear(pr)
            local wearOver = M.admits(wearDie, pcap) and 0 or wearDie - pcap
            local freeDie = Board.capDieFree(pr)
            local freeOver = M.admits(freeDie, pcap) and 0 or freeDie - pcap
            capExceed3 = math.max(capExceed3, freeOver)
            under3 = under3 and freeOver == 0
            capExceed2 = math.max(capExceed2, capOver)
            capExceed1 = math.max(capExceed1, wearOver)
            under2 = under2 and capOver == 0
            under1 = under1 and wearOver == 0
            rank.max_exceed = math.max(rank.max_exceed, over)
            rank.sum_exceed = rank.sum_exceed + over
            rank.max_die = math.max(rank.max_die, pr.die)
            rank.sum_die = rank.sum_die + pr.die
            if firstCall then pr.firstOver = over end
        end
        if firstCall then rank.first_max_exceed, rank.first_sum_exceed = rank.max_exceed, rank.sum_exceed end
        -- a unit the retry remembers losing (pr.remembered, set where the lookahead's second
        -- phase reaches its cap) has its first excess, the one that orders plans over the cap
        -- (M.outranks), read as its cap reads it: both phases. Else a plan that keeps it safe
        -- one phase and dead the next leads every plan over the cap that moves it (run tr764o:
        -- band 6's retry, turn 2, Amelia's 1.0 plans led the 0.25 ones on a first excess of 0)
        for _, pr in ipairs(st.protected) do
            if pr.remembered and not pr.firstBoth then
                pr.firstBoth = true
                local pcap = capOf(pr.charId)
                local capDie = capDieOf(pr)
                local capOver = M.admits(capDie, pcap) and 0 or capDie - pcap
                rank.first_max_exceed = math.max(rank.first_max_exceed, capOver)
                rank.first_sum_exceed = rank.first_sum_exceed + capOver - (pr.firstOver or 0)
            end
        end
        -- a plan that does not advance is no plan once the stall reading fired (ADR 0439); one
        -- under the cap that brings a goal nearer than the army has ever had it is not idle
        -- (#744, #698): the cap already keeps it safe, and idling it handed the turn to a
        -- 0.93-death bait. Against the best so far, not this board: a shuffle always nears
        -- something, and read against this turn it played the all-wait plan over every boss
        -- wound for 30 turns (Ch15, Ch21). `idleOn` still turns on only for a real advance
        -- (pick()), so a march never switches the rule on. Read at each stage's own excess
        local function idleAt(excess)
            st.capExceed = excess
            return idleOn and not advancing(st)
                and not (excess == 0 and M.setsLow(nearOf(st), bestNear))
        end
        local idle1, idle2, idle3 = idleAt(capExceed1), idleAt(capExceed2), idleAt(capExceed3)
        -- a plan whose wear the budget skipped has no wear read to pass: unknown is no safe
        -- (ADR 0517), so only stage 2 can admit it
        if rank.wear_unread == 1 then under1 = false end
        -- both stages' verdicts, idle read now, kept: a stage move only picks one (settle())
        st.stages = { { capExceed = capExceed1, idle = idle1, admitted = under1 and not idle1 },
                      { capExceed = capExceed2, idle = idle2, admitted = under2 and not idle2 },
                      { capExceed = capExceed3, idle = idle3, admitted = under3 and not idle3 } }
        rank.admitted1, rank.admitted2 = st.stages[1].admitted, st.stages[2].admitted
        rank.admitted3 = st.stages[3].admitted
        settle(st)
    end
    -- One enemy phase outcome's strikes on `units` ({ id, charId, hp, maxhp?, back?, fought?,
    -- heal? }): per id { d (its chance to die), t (HP taken), sh (HP short at the end, when
    -- maxhp is given), n (strikes) }, and the chance no unit whose death ends the game dies. A
    -- unit with `back` (our counter's blows on it, from the plan's attack, left to the likeliest
    -- way)
    -- plays each way the counter goes: on `fought`, the HP it struck at, a counter that kills
    -- it is score()'s death and never the phase's; one that leaves it standing leaves it on
    -- that HP plus `heal`, what the plan heals it by after, and the phase strikes it there
    -- (PR #585 re-review: a heal after the counter is no heal for a unit the counter killed).
    -- `low`: the least HP the unit can be left alive at, over every way (the wear's gate, ADR
    -- 0495); nil when it is struck by nothing or lives in no way.
    local leastLeft = sight.leastLeft
    local uncapped = sight.uncapped or function(t) return t.takenDist end
    local function lower(a, b) return b == nil and a or Goals.lowest(a, b) end
    local function notrap(u)
        local c = copy(u)
        c.trapBlows = nil
        return c
    end
    local function struckIn(strikes, units)
        local onUnit, res, none = blowsOn(strikes), {}, 1
        for _, u in ipairs(units) do
            local phase = onUnit[u.id] or {}
            local struck = #phase
            -- the traps due this turn (`u.trapBlows`, sight.trapBlows) fire after the phase: blows
            -- that always land, then the poison's. A unit they leave on 0 reads as a death, and one that
            -- lives reads them as damage taken (so the wear's `low` and the HP the plan keeps)
            if u.trapBlows then phase = withTrap({ table.unpack(phase) }, u.trapBlows) end
            local d, t = odds(phase, u.hp)
            local sh = u.maxhp and (u.maxhp - u.hp) + t
            local low = leastLeft and #phase > 0 and leastLeft(phase, u.hp) or nil
            if u.back then
                d, sh, low = 0, 0, nil
                for b, pb in pairs(u.back[1]) do
                    if pb > 0 and b >= u.fought then
                        sh = sh + pb * u.maxhp
                    elseif pb > 0 then
                        local left = math.min(u.maxhp, u.fought - b + u.heal)
                        local pd, pt = odds(phase, left)
                        d = d + pb * pd
                        sh = sh + pb * ((u.maxhp - left) + pt)
                        if leastLeft and #phase > 0 then low = lower(low, leastLeft(phase, left)) end
                    end
                end
            end
            res[u.id] = { d = d, t = t, sh = sh, n = struck, low = low }
            if gameOver[u.charId] then none = none * (1 - d) end
        end
        return res, none
    end
    local function judge(st)
        local planned, at, nth = {}, {}, {}
        for i, a in ipairs(st.acts) do at[a.unitId], nth[a.unitId] = a, i end
        for _, u in ipairs(ctx.blues) do
            local a = at[u.id]
            local at = a and endTile(a)
            local attacks = a and a.act == "attack"
            -- wear: the weapon uses its act is expected to spend off the item in bag slot
            -- wearSlot, at the HP the plan leaves its target (score's fx.wear), so the phase
            -- reads it with what is left (#644)
            local w = st.wear[u.id]
            planned[#planned + 1] = { unit = u, x = at and at.x or u.x, y = at and at.y or u.y,
                                      hp = st.hp[u.id] or u.hp,
                                      -- a unit the plan acts ends its action there, the nth
                                      -- act: the game runs the chapter's Misc events after it
                                      -- (#712, waitsIn)
                                      acted = a ~= nil, order = nth[u.id],
                                      -- a strike's weapon, or a wait's held one (a bait's,
                                      -- a gentle wait's or strike's): the one its counter answers with
                                      slot = (attacks or (a and a.act == "wait")) and a.slot or nil,
                                      wearSlot = w and w.slot, wear = w and w.uses }
        end
        local reds = {}
        -- each uncertain kill, and each counter that can leave its attacker on more than one HP,
        -- played every way it goes: one way alone (an enemy gone at a kill >= M.GONE, else standing
        -- at its likeliest HP; our attacker at its likeliest HP after the counter) hides the way
        -- the rolls go otherwise. Vanilla Ch5 turn 5: Eirika's attack killed an enemy the plan kept
        -- standing, and Joshua's AI turned on her. Manchego Stars ch03 (T100b): Wolfram's attack
        -- missed, the counter left him on 3 HP, and the AI that had passed him by at his mean HP
        -- (before ADR 0463) killed him. A unit whose blow is the only one on its target plays the
        -- exchange's own pairs (sight's `joint`), so a counter is played only where our blow did
        -- not kill first; any other counter is played on its own spread. The most uncertain are
        -- played first, BRANCH of them at most; one that would take the ways past 2^BRANCH keeps
        -- its likeliest HP and a narrower one after it is still played. Each left unsplit is
        -- counted (`averaged`) so it is never silent.
        local dims, gone = {}, copy(st.gone)
        local only = {}   -- target id -> the unit whose blow is the plan's only one on it
        for uid, x in pairs(st.fought) do
            if x.exchange and #(st.kill[x.exchange.target] or {}) == 1 then
                only[x.exchange.target] = uid
            end
        end
        local jointDone = {}   -- the units whose own exchange's joint a dim above plays
        for id, blows in pairs(st.kill) do
            -- the plan's blows on it together, at its own HP: each blow alone was scored at the
            -- HP the earlier ones leave on average, which can call a sure kill short. Gone or
            -- standing by that composed chance. The board the phase meets holds it at the
            -- likeliest HP all the blows leave it alive at (`reds`, ADR 0463), never the mean
            -- st.enemyHp scores by; a way that lives keeps the same (`left`)
            local hp = byId[id].hp
            local p = killOdds(st, id)
            reds[id] = likeliest(blows, hp)
            gone[id] = p >= M.GONE or nil
            local uid = only[id]
            if p > 0 and p < 1 and uid then
                local list = sight.jointAt(st.fought[uid].exchange.joint, hp)
                for _, w in ipairs(list) do w.uid = uid end
                dims[#dims + 1] = { id = id, key = "k" .. id, ways = list }
                jointDone[uid] = true
            elseif p > 0 and p < 1 then
                dims[#dims + 1] = { id = id, key = "k" .. id, ways = {
                    { p = p, dead = true },
                    { p = 1 - p, dead = false, left = reds[id] } } }
            end
        end
        for uid, x in pairs(st.fought) do
            if not jointDone[uid] then
                local list = {}
                for b, p in pairs(x.back[1]) do
                    if p > 0 then list[#list + 1] = { p = p, back = b, uid = uid } end
                end
                table.sort(list, function(x, y) return x.back < y.back end)
                if #list > 1 then dims[#dims + 1] = { id = uid, key = "c" .. uid, ways = list } end
            end
        end
        for _, d in ipairs(dims) do
            local top = 0
            for _, w in ipairs(d.ways) do top = math.max(top, w.p) end
            d.unsure = 1 - top
        end
        table.sort(dims, function(x, y)
            if x.unsure ~= y.unsure then return x.unsure > y.unsure end
            return x.key < y.key
        end)
        -- the phase as the likeliest way leaves it: what the lookahead plays on (nextPhase)
        -- `list`'s units as way `w` leaves them: one its counter killed gone (that death is
        -- score()'s, never the phase's), one it played the counter on at the HP it left, with
        -- field `clear` dropped (what that HP already holds); `idOf` reads a unit's id
        local function inWay(list, w, idOf, clear)
            local out = {}
            for _, x in ipairs(list) do
                local id = idOf(x)
                if not w.dead[id] then
                    if w.hp[id] then
                        local q = copy(x)
                        q.hp = w.hp[id]
                        if clear then q[clear] = nil end
                        out[#out + 1] = q
                    else
                        out[#out + 1] = x
                    end
                end
            end
            return out
        end
        -- The blues as way `w` leaves them. A re-listed act (menusFor) needs enemies dead; where
        -- a kill missed in this way (w.gone lacks one the act needs), that act is not played:
        -- M.surprise replans before the next act, so its unit still stands on its board tile,
        -- not the planned one, which may be the living enemy's own (the phase's standOn would
        -- take the enemy's cell). That unit has no counter to play either (`unacted`); its
        -- `hit` entry (below) keeps the HP the planned act left it, a pessimism ADR 0431 names.
        -- A unit whose act comes after one not played, and ends on that unit's board tile, could
        -- move there only once the other had left: it stays put too (else two blues share a tile
        -- and the phase's standOn overwrites one). The plan's order, one pass, so a chain follows.
        local function bluesIn(w)
            local back, held = {}, {}
            for _, a in ipairs(st.acts) do
                local lost = false
                for id in pairs(a.needs and a.needs.gone or {}) do
                    lost = lost or not w.gone[id]
                end
                local e = endTile(a)
                if lost or held[e.x .. "," .. e.y] then
                    local u = byId[a.unitId]
                    back[a.unitId], held[u.x .. "," .. u.y] = true, true
                end
            end
            local list = planned
            for i, p in ipairs(planned) do
                if back[p.unit.id] then
                    if list == planned then list = copy(planned) end
                    list[i] = { unit = p.unit, x = p.unit.x, y = p.unit.y, hp = p.unit.hp,
                                unacted = true, acted = false }
                end
            end
            return inWay(list, w, function(p) return not p.unacted and p.unit.id or nil end)
        end
        local blues0 = bluesIn({ gone = gone, dead = {}, hp = {} })
        -- the recruits the plan Talks over join the player on their tiles (#766): the judged
        -- phase stands each as a blue unit (sight's plan.joined), where the reds may strike it,
        -- so its death is read as a player unit's (`ours` below), never left out with the gone
        local joined = talkedIn(st.acts)
        local trades = M.tradesIn(st.acts)
        -- the Phantoms the plan's Summons call: each stands on its tile as a blue unit in the
        -- judged phase (sight's plan.summons), where the reds may strike it instead of a unit
        local summons = st.summons
        -- the blue units its acts load that a retry saw them load (#849): each stands in the
        -- judged phase on its remembered tile (sight's plan.loads), where the reds may strike it
        local loads = loadsIn(st.acts)
        -- which tile of its shortlist each stands on (sight's M.stepLoaded; judgeLoads' pick)
        for _, l in ipairs(loads or {}) do l.pick = st.loadPick end
        st.phase = { blues = blues0, waits = M.waitsIn(planned, {}, blues0), gone = gone, reds = reds,
                     redWear = st.redWear, joined = joined, summons = summons,
                     opened = st.opened, carry = st.carry, trades = trades, loads = loads }
        local ways = { { p = 1, gone = gone, reds = reds, hp = {}, dead = {} } }
        st.branched, st.floored = 0, 0
        for _, d in ipairs(dims) do
            if st.branched >= M.BRANCH then break end
            -- a dim too wide for the ways left keeps the likeliest way; a narrower one after it is
            -- still played
            if #ways * #d.ways <= 2 ^ M.BRANCH then
                local nxt, split = {}, false
                for _, w in ipairs(ways) do
                    -- a way splits on this kill only while the chance off its likeliest side is at
                    -- least sight's floor of the whole plan (ADR 0415); below it the way keeps its
                    -- likeliest side, as a dim past BRANCH does. A counter's dim of three or more
                    -- ways may still leave one of its ways rarer than the floor: the bound is on
                    -- the chance off the likeliest, and BRANCH bounds the ways
                    if w.p * d.unsure < floor then
                        nxt[#nxt + 1] = w
                        st.floored = st.floored + 1
                    else
                        split = true
                        for _, o in ipairs(d.ways) do
                            local n = { p = w.p * o.p, gone = w.gone, reds = w.reds, hp = w.hp,
                                        dead = w.dead }
                            if o.dead ~= nil then
                                n.gone = copy(w.gone)
                                n.gone[d.id] = o.dead or nil
                                if not o.dead then
                                    n.reds = copy(w.reds)
                                    n.reds[d.id] = o.left
                                end
                            end
                            if o.uid then
                                -- the HP the counter leaves, on the HP the unit fought at (score's
                                -- act.unitHp, the board's): a counter that kills it there kills it,
                                -- whatever the plan heals it by after; a unit that lives gets the
                                -- heal (struckIn's `heal`), never past its max
                                local u = byId[o.uid]
                                if u.hp - o.back <= 0 then
                                    n.dead = copy(w.dead)
                                    n.dead[o.uid] = true
                                else
                                    n.hp = copy(w.hp)
                                    n.hp[o.uid] = Board.addHp(u.hp - o.back, st.healed[o.uid] or 0, u.maxhp)
                                end
                            end
                            nxt[#nxt + 1] = n
                        end
                    end
                end
                ways = nxt
                -- a kill every way floored was split nowhere: it is left to the likeliest way
                if split then st.branched = st.branched + 1 end
            end
        end
        st.averaged = #dims - st.branched
        local strikes, outcomes, top, total = {}, {}, nil, 0
        -- a plan that takes the Seize ends the chapter there: the game plays no enemy phase
        -- after it, so none is judged (ADR 0405). Read against one, the Seize was over the cap
        -- for a death that could not happen (vanilla Ch8, run goal8b, campaign 4001 turn 19: the
        -- thief's 63.5%, far from the throne; he died and the win came a turn later). A counter
        -- to a blow struck before the Seize is still the cap's (st.fought, below).
        local phase = not seizesIn(st) and sight.enemyPhase
        -- the counter kills the phases left unsplit (sight's `unsplit`, M.phaseWays): counted
        -- apart from `averaged`, which stays the plan's own uncertain kills past BRANCH
        local unsplit = 0
        local ours = {}   -- [recruit id] = its blue id in the phase (sight's .joined)
        local summoned = {}   -- [summoner id] = its Phantom as the phase stood it (sight's .summoned)
        local loaded = {}   -- [i] = plan.loads[i] as the phase stood it (sight's .loaded, #849)
        local unjoined = 0   -- the recruits no blue slot was free for (sight's .unjoined)
        -- each way's staged board and chance, and the units its own counters killed: what the
        -- playout judge plays (PT_PLAYOUT, ADR 0512)
        st.playWays = {}
        -- the status staves the phase casts on units, by target: the status and the best hit
        -- chance any way read (sight's .casts; Planner.statusLands, ADR 0544)
        st.casts = {}
        for i, w in ipairs(ways) do
            if phase then cost.phases = cost.phases + 1 end
            if now then now.phases = cost.phases end
            local blues = bluesIn(w)
            local args = { blues = blues, waits = M.waitsIn(planned, w.dead, blues), gone = w.gone,
                           reds = w.reds, joined = joined, summons = summons,
                           redWear = st.redWear, mass = w.p,
                           opened = st.opened, carry = st.carry,
                           trades = trades, loads = loads }
            st.playWays[i] = { p = w.p, plan = args, dead = w.dead }
            local s = phase and phase(args) or {}
            unsplit = unsplit + (s.unsplit or 0)
            cost.probes = cost.probes + (s.probes or 0)
            cost.probe_max = math.max(cost.probe_max, s.probes or 0)
            cost.unprobed = cost.unprobed + (s.unprobed or 0)
            if (s.unprobed or 0) > 0 then cost.probe_full = cost.probe_full + 1 end
            unjoined = math.max(unjoined, s.unjoined or 0)
            cost.unloaded = math.max(cost.unloaded, s.unloaded or 0)
            cost.area_positional = cost.area_positional + (s.areaPositional or 0)
            cost.area_truncated = cost.area_truncated + (s.areaTruncated or 0)
            for _, o in ipairs(s.outcomes or { { p = 1, strikes = s } }) do
                outcomes[#outcomes + 1] = { p = w.p * o.p, strikes = o.strikes, way = i }
                total = total + w.p * o.p
            end
            if not top or w.p > top then strikes, top = s, w.p end
            -- each joined recruit's blue id, the one the phase's strikes on it carry: the
            -- game's free slot, alike in every way
            for id, blue in pairs(s.joined or {}) do ours[id] = blue end
            -- each Phantom the phase stood (a summoner's id -> its record): the same in every way
            for id, ph in pairs(s.summoned or {}) do summoned[id] = ph end
            -- each remembered arrival the phase stood: the same in every way
            for i, l in pairs(s.loaded or {}) do loaded[i] = l end
            for _, c in ipairs(s.casts or {}) do
                local was = st.casts[c.target]
                if not was or c.p > was.p then st.casts[c.target] = { status = c.status, p = c.p } end
            end
        end
        -- the most tiles any of them was shortlisted (judgeLoads reads the others)
        st.loadChoices = 1
        for _, l in pairs(loaded) do st.loadChoices = math.max(st.loadChoices, l.choices or 1) end
        cost.averaged = cost.averaged + st.averaged
        cost.unsplit = cost.unsplit + unsplit
        cost.unjoined = math.max(cost.unjoined, unjoined)
        cost.floored = cost.floored + st.floored
        -- mutually exclusive branches, their chances normalized to sum to 1 (FR-009)
        local wayP = {}
        for _, o in ipairs(outcomes) do
            if total ~= 1 then o.p = total > 0 and o.p / total or 0 end
            wayP[o.way] = (wayP[o.way] or 0) + o.p
        end
        -- the audit's branch weights (FR-020): the likeliest AUDIT_WAYS ways' chances, rounded
        st.weights = {}
        for i = 1, #ways do st.weights[i] = wayP[i] or 0 end
        table.sort(st.weights, function(x, y) return x > y end)
        for i = #st.weights, M.AUDIT_WAYS + 1, -1 do st.weights[i] = nil end
        for i, p in ipairs(st.weights) do st.weights[i] = math.floor(p * 1e4 + 0.5) / 1e4 end
        -- each unit's chance to die, HP lost and the strikes on it, over every way the phase went
        local judged = st.base
        local die, taken, short, struck, low = {}, {}, {}, {}, {}
        local byWay = {}   -- per unit, per way: its share of the death chance there
        -- the chance the game ends in the phase: per outcome, any unit whose death ends it
        -- dies there; deaths in one outcome may come together, never across outcomes
        local overAll = 0
        -- per unit, player and green, the enemies that strike it in any outcome
        local strikers = {}
        -- a green the plan Talks over is a player unit in this phase (`recruited` below), its
        -- green id gone from the board: it is read once, as a player unit
        local greens = greens
        if next(ours) then
            local kept = {}
            for _, g in ipairs(greens) do
                if not ours[g.id] then kept[#kept + 1] = g end
            end
            greens = kept
        end
        for _, g in ipairs(greens) do strikers[g.id] = {} end
        for _, p in ipairs(planned) do strikers[p.unit.id] = {} end
        -- the Phantoms, in their summoners' id order: read like a unit of the party for the strikes on
        -- it, never paid (their death is free: loss, protect), reported in the prediction
        local phantoms = {}
        for _, sid in ipairs(sortedKeys(summoned)) do
            phantoms[#phantoms + 1] = summoned[sid]
            strikers[summoned[sid].id] = {}
        end
        -- the recruits the plan Talks over, each as the phase stands it: a player unit, under
        -- its blue id, at the HP it has, with its own charId
        local recruited = {}
        for _, id in ipairs(sortedKeys(ours)) do
            local r = byId[id]
            recruited[#recruited + 1] = { id = ours[id], charId = r.charId, x = r.x, y = r.y,
                                          hp = st.enemyHp[id] or r.hp, from = id }
            strikers[ours[id]] = {}
        end
        -- and the blue units the plan's acts load that a retry saw them load (#849), each as the
        -- phase stood it (`loadedBy`: the unit whose act loads it): a player unit in the phase,
        -- read as a recruit who joins is (the strikes on it, its death paid in the value), so a
        -- plan whose other units shield it, block its strikers or kill them reads it safer. Its
        -- death is no admission's (protect, below): ranked by `fell_recruit` and paid in the
        -- value, never a reason a visit's plan fails the cap, so a village about to close is
        -- still visited (its forfeit ranks first)
        for _, i in ipairs(sortedKeys(loaded)) do
            local l = loaded[i]
            recruited[#recruited + 1] = { id = l.id, charId = l.charId, x = l.x, y = l.y, hp = l.hp,
                                          loadedBy = loads[i].by }
            strikers[l.id] = {}
        end
        -- per recruit, its chance our counter kills it (the phase's own `felled`) and the units
        -- on the player's side it strikes, whose other acts may save it (vanilla Ch5: Joshua,
        -- killed by Seth's counter on turn 3, the planner paying nothing for it)
        local felled, struckBy, fell, winStruck = {}, {}, 0, {}
        local countered = {}   -- per red enemy, the chance our counters kill it in the phase
        local learnt = 0   -- the experience our counters are expected to earn in the phase
        local hit = {}
        for _, p in ipairs(planned) do
            local id = p.unit.id
            local fought = st.fought[id]
            hit[#hit + 1] = { id = id, charId = p.unit.charId, hp = p.hp,
                              maxhp = p.unit.maxhp or p.hp, back = fought and fought.back,
                              fought = p.unit.hp, heal = st.healed[id] or 0,
                              trapBlows = trapDists(p.unit, p.x, p.y) }
        end
        for _, g in ipairs(greens) do
            local c = (st.carry or {})[g.id]
            local gx, gy = g.x, g.y
            if c and c.x then gx, gy = c.x, c.y end
            hit[#hit + 1] = { id = g.id, charId = g.charId, hp = g.hp, trapBlows = trapDists(g, gx, gy) }
        end
        for _, r in ipairs(recruited) do
            hit[#hit + 1] = { id = r.id, charId = r.charId, hp = r.hp, trapBlows = trapDists(r, r.x, r.y) }
        end
        for _, ph in ipairs(phantoms) do
            hit[#hit + 1] = { id = ph.id, charId = ph.charId, hp = ph.hp, trapBlows = trapDists(ph, ph.x, ph.y) }
        end
        st.phase.hit = hit
        -- per way: a counter it plays struck on the HP it left (no chain: the counter is
        -- already in that HP), a unit the counter killed out of the phase
        local hitOf = {}
        for i, w in ipairs(ways) do
            hitOf[i] = inWay(hit, w, function(u) return u.id end, "back")
        end
        -- The wear (ADR 0421, 0495): what the army can heal a unit of the plan by in each of the
        -- M.WEAR - 1 turns between the next enemy phase and the last it reads: the more of its own
        -- best heal (sight.salve) and the best staff of a healer of the army that gets within
        -- that staff's reach of it next turn (healsNext; as the healer stays by), each while its
        -- uses last, a healer's staff for one struck unit only (`healerOf`). The judged phase
        -- then decides (`worn`, below) whether its HP carries: a heal that holds it at what it
        -- has now in every way leaves the next phase as its reading, one that falls short (a
        -- Vulnerary's 10 after a blow of 25) is carried into the phases after.
        -- A use the plan itself spends this turn is gone by then: the unit's own heal it drinks
        -- (a self-heal of its best amount) and the staff a healer casts (run w495d29: charId 29
        -- drank his last Vulnerary in the plan, and the wear healed him with it next turn too).
        -- A healer casts once a turn, so its staff is read for one struck unit only, the first
        -- it heals (planned order; `healerOf`, healer id -> that unit's id), through every turn
        -- the wear reads: two units in one healer's reach read as both healed hid the wear of
        -- the one it cannot reach in time (PR #802 review).
        local plannedBy, healsOf, actOf, healerOf = {}, {}, {}, {}
        for _, p in ipairs(planned) do plannedBy[p.unit.id] = p end
        for _, a in ipairs(st.acts) do actOf[a.unitId] = a end
        -- -> { [turn] = HP healed }, or nil when the wear has no read (no salve or move read)
        local function healsFor(id)
            if healsOf[id] ~= nil then return healsOf[id] or nil end
            local p, out = plannedBy[id], false
            if p ~= nil and sight.salve ~= nil and sight.turnsTo ~= nil then
                local own, staff, staffUses, healer = sight.salve(p.unit), 0, 0, nil
                for _, q in ipairs(planned) do
                    if q ~= p and not healerOf[q.unit.id] then
                        local qa = actOf[q.unit.id]
                        for _, sv in ipairs(Bot.healStaves(sight, q.unit)) do
                            local left = (sv.uses or M.WEAR)
                                - ((qa and qa.act == "staff" and qa.slot == sv.slot) and 1 or 0)
                            if left > 0 and (sv.amount or 0) > staff
                                and healsNext(q, p, sv.range or 1) then
                                staff, staffUses, healer = sv.amount, left, q.unit.id
                            end
                        end
                    end
                end
                out = {}
                local uses = own and own.uses or 0
                local mine = actOf[id]
                if own and mine and mine.act == "item" and mine.amount == own.amount then
                    uses = uses - 1
                end
                local cast = false
                for i = 1, M.WEAR - 1 do
                    local s = staffUses > 0 and staff or 0
                    if uses > 0 and own.amount > s then
                        out[i], uses = own.amount, uses - 1
                    else
                        out[i] = s
                        if s > 0 then staffUses, cast = staffUses - 1, true end
                    end
                end
                -- the healer is this unit's only when its staff heals it on some turn and the
                -- phase leaves it hurt: one whose own heal is the larger, or no blow lands on,
                -- leaves it to the next (PR #802 re-review)
                if healer and cast and low[id] ~= nil and low[id] < p.unit.hp then
                    healerOf[healer] = id
                end
            end
            healsOf[id] = out
            return out or nil
        end
        local ends = endsIn(st)
        -- The key a thief takes in the phase (#711): per unit a thief robs of its last chest
        -- opener in some outcome, the chance it lives AND keeps one, summed per outcome (the
        -- game's own AI decided the theft, sight's pilfer; a plan that moves the holder out of
        -- reach, or kills the thief, reads none). A chest it would have opened is worth that
        -- much of what it was, and a way where the thief also kills the holder counts once.
        -- A theft of an item the game ranks above the stat boosters (th.spoils) by a thief that
        -- keeps it (not th.drops: its death gives it back, and clean is the end state) costs the
        -- clean clear whatever else it takes: a forfeit of its own (`spoiled`, robbed id -> its
        -- thieves' ids, kept as st.thieves for the mend, ADR 0475). A holder robbed of its last
        -- opener in a way past DUST is the mend's too (`locked`, kept as st.lockThieves): the
        -- beam never sees the chests it loses (vanilla Ch16 s4005, R5: Eirika's Chest Key).
        -- What either case takes (`stolen`, robbed id -> the item ids, kept as st.stolen) is
        -- what the mend's hand-off moves out of reach (Bot.handoffsFor).
        -- A looter's theft (st.loots: it holds a chest's item last) spoils whatever it takes:
        -- ActionSteal's UnitAddItem puts the stolen item after the chest's and its death drops
        -- only the last (bmmind.c), so the chest is lost though the theft is given back. A chest's
        -- weapon is on no steal list, so sight.pilfer's displaced-item read never flags it
        -- (vanilla Ch16, R7 s4005 a2, s4007 a1, l808a a3: the west thief looted (3,12)'s
        -- Tomahawk, stole from a unit beside it, and its kill gave back only the theft)
        local robbed, keeps, spoiled, locked, stolen = {}, {}, {}, {}, {}
        local function took(th)
            stolen[th.target] = stolen[th.target] or {}
            if th.item then stolen[th.target][th.item] = true end
        end
        for _, o in ipairs(outcomes) do
            local res, none = struckIn(o.strikes, hitOf[o.way])   -- none: no game-over unit dies
            local robbedHere = {}
            for _, th in ipairs(o.strikes.thefts or {}) do
                if th.lock then robbedHere[th.target], robbed[th.target] = true, true end
                if th.lock and o.p > M.DUST then
                    locked[th.target] = locked[th.target] or {}
                    locked[th.target][th.thief] = true
                    took(th)
                end
                -- a holder the same way surely kills loses the item with its life: that way's
                -- death is the plan's cost, not a theft as well
                local dies = res[th.target] and res[th.target].d >= 1 - M.DUST
                local keepsLoot = th.spoils and not th.drops
                local buries = st.loots and st.loots[th.thief]
                if (keepsLoot or buries) and not dies and o.p > M.DUST then
                    spoiled[th.target] = spoiled[th.target] or {}
                    spoiled[th.target][th.thief] = true
                    -- a buried chest is lost whatever item the theft takes: handing that item
                    -- off undoes nothing, so only a kept spoiling item is the hand-off's
                    if keepsLoot then took(th) end
                end
            end
            for _, u in ipairs(hitOf[o.way]) do
                local id, r = u.id, res[u.id]
                if not robbedHere[id] then keeps[id] = (keeps[id] or 0) + o.p * (1 - r.d) end
                die[id] = (die[id] or 0) + o.p * r.d
                byWay[id] = byWay[id] or {}
                byWay[id][o.way] = (byWay[id][o.way] or 0) + o.p * r.d
                taken[id] = (taken[id] or 0) + o.p * r.t
                if r.sh then short[id] = (short[id] or 0) + o.p * r.sh end
                struck[id] = math.max(struck[id] or 0, r.n)
                if o.p > M.DUST then low[id] = lower(low[id], r.low) end
            end
            overAll = overAll + o.p * (1 - none)
            -- the strikers our counters fell (felled): the boss, or a Rout's last enemy, is the win
            local p, by = M.fellBy(o.strikes, ends)
            for _, t in ipairs(by) do winStruck[t] = true end
            fell = fell + o.p * p
            -- what our units' counters learn in this way of the phase: each strike's own
            -- exchange, played at the HPs the phase had left when it came (ADR 0414)
            for _, s in ipairs(o.strikes) do
                if s.taught and s.targetHp then
                    learnt = learnt + o.p * taught(s.taught, s.joint, s.strikerHp, s.targetHp, true)
                end
            end
            for _, s in ipairs(o.strikes) do
                local striker = s.enemy and byId[s.enemy]
                if striker and striker.faction == "red" and not st.recruits[s.enemy] then
                    countered[s.enemy] = (countered[s.enemy] or 0) + o.p * (s.felled or 0)
                end
                if strikers[s.target] and s.enemy then strikers[s.target][s.enemy] = true end
                -- a berserk strike's striker is struck by its target's counter (blowsOn)
                if s.berserk and strikers[s.enemy] then
                    strikers[s.enemy][s.target] = true
                end
                if st.recruits[s.enemy] or st.loose[s.enemy] then
                    felled[s.enemy] = (felled[s.enemy] or 0) + o.p * (s.felled or 0)
                    struckBy[s.enemy] = struckBy[s.enemy] or {}
                    struckBy[s.enemy][s.target] = true
                end
            end
        end
        -- the fog's strikes, after the phase: on the HP the phase is expected to leave. Joined
        -- to the unit's death below (protect, ADR 0529). Read here, not when the rank first
        -- reaches it: M.outranks runs inside table.sort, and a sandbox call there yields
        -- across a C call (every scout-ch6 run crashed so, review of #598)
        st.fogBy, st.fogSum = {}, 0
        -- whether the plan ends the chapter (a plan that wins meets no enemy phase)
        local won = winOf(st, fell)
        -- the fog read of unit `u` on (x, y) at `hp`, paid into the plan's sum. None is asked
        -- where the plan wins for certain: its fog is paid at 0, and a strike is a game read
        -- (#843's cost). A unit the phase leaves no HP is read none by the fog read itself
        local function addFog(u, x, y, hp)
            if won >= 1 then return end
            local f = fogDie(u, x, y, hp)
            if f > 0 then st.fogBy[u.id], st.fogSum = f, st.fogSum + f end
        end
        for _, p in ipairs(planned) do addFog(p.unit, p.x, p.y, p.hp - (taken[p.unit.id] or 0)) end
        -- a green meets the fog where the plan leaves it (#713): a green whose death spoils the
        -- clear is paid as a player unit's (below, M.greenPaid), so its fog read is summed with
        -- theirs; any other green's is not (#788). A carried one meets none
        for _, g in ipairs(greens) do
            local c = (st.carry or {})[g.id]
            local gx, gy = g.x, g.y
            if c and c.x then gx, gy = c.x, c.y end
            if M.greenPaid(st, g, gated) and not (c and c.by) and (g.onField or (c and c.x)) then
                addFog(g, gx, gy, g.hp - (taken[g.id] or 0))
            end
        end
        -- A joined recruit meets no fog read: the fog's strike (Bot.fogRead, sight.strike) is
        -- read on the real board, where she is still red and no red strikes her, and her blue
        -- unit lives only inside the judged phase. Her death in the phase is read in full
        -- above
        st.predict = {}
        for _, g in ipairs(greens) do
            if M.greenPaid(st, g, gated) then
                judged = judged - loss(W, st, g.charId) * die[g.id]
            end
            local by = sortedKeys(strikers[g.id])   -- a list: the record is logged as JSON
            -- where the plan leaves it: a dropped green on its drop tile, a carried one on its
            -- carrier's (it read the board's tile)
            local c = (st.carry or {})[g.id]
            local gx, gy = g.x, g.y
            if c and c.x then gx, gy = c.x, c.y end
            for _, p in ipairs(c and c.by and planned or {}) do
                if p.unit.id == c.by then gx, gy = p.x, p.y end
            end
            st.predict[#st.predict + 1] = { id = g.id, charId = g.charId, x = gx, y = gy,
                                            hp = g.hp, die = die[g.id], taken = taken[g.id],
                                            strikes = struck[g.id], strikers = by,
                                            green = true }
        end
        -- in id order: the judged sum and the trace are the same every run
        for _, id in ipairs(sortedKeys(felled)) do
            if felled[id] > 0 then
                local r = byId[id]
                st.predict[#st.predict + 1] = { id = id, charId = r.charId, x = r.x, y = r.y,
                                                hp = st.enemyHp[id] or r.hp, die = felled[id],
                                                taken = 0, strikes = 0,
                                                struck = sortedKeys(struckBy[id]), recruit = true }
            end
        end
        -- a joined recruit is a player unit: its death is paid as one's (`joined`: its red id)
        for _, r in ipairs(recruited) do
            judged = judged - loss(W, st, r.charId) * (die[r.id] or 0)
            st.predict[#st.predict + 1] = { id = r.id, charId = r.charId, x = r.x, y = r.y,
                                            hp = r.hp, die = die[r.id], taken = taken[r.id],
                                            strikes = struck[r.id],
                                            strikers = sortedKeys(strikers[r.id]), joined = r.from,
                                            loaded = r.loadedBy }
        end
        -- a Phantom's strikes and chance to die: reported, never paid
        for _, ph in ipairs(phantoms) do
            st.predict[#st.predict + 1] = { id = ph.id, charId = ph.charId, x = ph.x, y = ph.y,
                                            hp = ph.hp, die = die[ph.id] or 0,
                                            taken = taken[ph.id] or 0, strikes = struck[ph.id] or 0,
                                            strikers = sortedKeys(strikers[ph.id]), phantom = true }
        end
        for _, p in ipairs(planned) do
            local id = p.unit.id
            local by = sortedKeys(strikers[id])
            st.predict[#st.predict + 1] = { id = id, charId = p.unit.charId, x = p.x,
                                            y = p.y, hp = p.hp, die = die[id], taken = taken[id],
                                            strikes = struck[id], strikers = by }
            -- the HP the phase leaves it short: the plan's own deficit, then the enemy's
            -- a Phantom on the board is paid no death and no wound (start.phantoms)
            if not start.phantoms[p.unit.charId] then
                judged = judged - loss(W, st, p.unit.charId) * die[id] - W.taken * short[id]
            end
        end
        -- the goals, as the phase leaves them: who lives to take each, and each recruit our
        -- counter may have felled (its goal lost)
        local alive = {}
        for _, p in ipairs(planned) do alive[p.unit.id] = 1 - (die[p.unit.id] or 0) end
        st.opens = {}
        for id in pairs(robbed) do st.opens[id] = keeps[id] or 0 end
        M.opensAfterTrades(st.acts, st.opens)
        st.goalWorth = {}
        st.goalNow = goalTerm(st, alive, felled, st.goalWorth, fell)
        st.alive, st.felled = alive, felled   -- for the lookahead's later win (goalTerm again)
        judged = judged + st.goalNow + W.exp * learnt
        st.winFell, st.winStruck = fell, winStruck
        st.advances, st.woundOnly = advances(st, fell, countered)
        -- each way the phase went and its units' HP there, for the wear's later phases
        st.outcomes, st.hitOf = outcomes, hitOf
        -- the units the phase strikes that the turn after cannot heal back to the HP they have
        -- now in every way they live (its least HP alive, `low`, plus the first turn's heal), in
        -- id order: their HP carries through M.WEAR phases, the heals between (ADR 0495). "Now"
        -- is before the plan, so the HP its own counter takes is a loss the heal must cover too.
        -- One every way kills has no later phase to read
        st.worn, st.wearFor, st.wearHeals = {}, {}, {}
        for _, p in ipairs(planned) do
            local id = p.unit.id
            -- a unit only a trap chips is worn as one a blow chips (its `low` holds the trap)
            local heals = ((struck[id] or 0) > 0 or trapAt(p.x, p.y)) and healsFor(id)
            if heals and (not leastLeft or (low[id] ~= nil and low[id] + heals[1] < p.unit.hp)) then
                st.worn[#st.worn + 1] = id
                st.wearFor[id], st.wearHeals[id] = M.WEAR, heals
            end
        end
        -- what the plan's strikes spend of their weapons, and its hires, at the gold's points
        -- (#642, Bot's useCharge): the uses each spends at the HP the plan leaves its target
        -- (st.wear, the game's played ways), charged here, on the judged plan, and never on an
        -- act's own score, so the beam builds the plan a dear weapon's kill makes safe and the
        -- cap reads it first
        st.priced = 0
        for _, a in ipairs(st.acts) do
            local w = st.wear[a.unitId]
            st.priced = st.priced + W.gold * (a.useCharge or 0) * (w and w.uses or 0)
            -- a paid Talk's hire (#766, Bot's hirePrice): the gold the paid-recruit script takes
            st.priced = st.priced + W.gold * (a.hirePrice or 0)
        end
        judged = judged - st.priced
        st.judged = judged
        st.strikes = strikes
        -- the protected units (FR-009): every blue, and any unit whose death ends the game; an
        -- allied green is not one. Each one's death chance, summed over the branches, against
        -- the style's cap, and the rank the plan is compared by
        st.keys = keysOf(st)
        -- what the plan forfeits for good (the ledger's goals it closes in any judged branch),
        -- how likely it ends the chapter, and the turns it gains toward each unit's goal
        local lost = {}
        for id, p in pairs(st.recruitHit) do lost[id] = p end
        for id, p in pairs(felled) do lost[id] = (lost[id] or 0) + p end
        for _, g in ipairs(greens) do
            if st.recruits[g.id] then lost[g.id] = (lost[g.id] or 0) + (die[g.id] or 0) end
        end
        -- every owed recruit on the field whose death is not the win: a loose one, or one a
        -- blue may Talk (its feasible row counts it once; without one, its death still costs
        -- the clean clear, ADR 0475)
        local owed = {}
        for _, set in ipairs({ st.loose, st.recruits }) do
            for id in pairs(set) do
                if byId[id] and not winByDeath(st, id) then owed[id] = true end
            end
        end
        -- and each one a FEASIBLE recruit row unlocks (a green no blue may Talk yet too: ADR
        -- 0541's chain, which Goals.forfeited loses with its row; a stalled or lost row's chain
        -- holds nothing there, so its unlocked units stay out of the set as there)
        for _, g in ipairs(goals) do
            for _, id in ipairs(feasibleRow(g) and g.unlocks or {}) do
                if byId[id] and not winByDeath(st, id) then owed[id] = true end
            end
        end
        st.thieves, st.lockThieves, st.stolen = spoiled, locked, stolen
        -- each door the plan opens that memory says brings reds, before the strikers its front
        -- needs stand ready (Bot's releasesOf): what that door's units lost before is lost again
        -- (#766: vanilla Ch14's (22,17) door, Rennac and the two chests he loots)
        local released = {}
        for _, r in ipairs(ctx.releases or {}) do
            if not r.staged and st.opened[r.key] then released[#released + 1] = r.stake end
        end
        -- the looters the plan kills for certain: a goal's forfeit is counted in any branch
        -- (FR-014), so a kill short of sure leaves the branches where the looter lives and takes
        -- its tile (st.gone's M.GONE floor is the score's expectation, not this; ADR 0504)
        local killed = {}
        for _, g in ipairs(goals) do
            local id = g.closer
            if id and st.kill[id] and byId[id] and killOdds(st, id) >= 1 - M.DUST then
                killed[id] = true
            end
        end
        -- the owed recruits our own blows fell (strike and counter): two plans that forfeit alike
        -- differ when one leaves her alive to be Talked later and the other kills her
        local fellRecruit = 0
        for id in pairs(owed) do
            fellRecruit = fellRecruit + (st.recruitHit[id] or 0) + (felled[id] or 0)
        end
        -- and each unit the plan's acts load that a retry saw them load (#849): the chance the
        -- phase kills it, the plan's own loss of a unit it brings, ranked as the recruits' is
        for _, r in ipairs(recruited) do
            if r.loadedBy then fellRecruit = fellRecruit + (die[r.id] or 0) end
        end
        st.forfeited = Goals.forfeited(ledger, goals, { win = winOf(st, fell), took = st.took,
                                                       killed = killed,
                                                       lost = lost, owed = owed,
                                                       stolen = spoiled, reach = reached(st),
                                                       gone = M.GONE, released = released })
        -- each unit's own share kept on the plan: the march record reads it per candidate, with no
        -- second read of the turns (best.march)
        if ctx.marchFlat then st.ownProgress = {} end
        local gain = progress(st, st.ownProgress)
        -- a skirmish (style.skirmish): the trainees' experience counts as progress
        -- (M.SKIRMISH_TRAINEE_TURNS), so it ranks inside the progress order
        st.trainedProgress = M.skirmishProgress(W, style, st.trained)
        gain = gain + st.trainedProgress
        -- the fog read's unseen strikes on each unit, on the ways the plan does not end the
        -- chapter: a plan that wins this turn meets no enemy phase (ADR 0529). The one owner of
        -- the fog's part of a death: greenDie, protect() and the mend's risky units read it
        st.fogPaid = {}
        for id, f in pairs(st.fogBy) do st.fogPaid[id] = f * (1 - won) end
        local greenDie = 0
        for _, g in ipairs(greens) do
            -- a game-over green is admission's, not here. A recruit's death is a forfeit too, and
            -- counted here as well: the forfeit is yes/no (any chance past Goals.DUST), so
            -- without its chance every plan that risks the recruit at all ties, and one that
            -- lowers it ranks no higher (vanilla Ch2's Ross, 37% in every turn-1 plan, #510).
            -- The forfeit ranks first, so this only breaks ties among plans that forfeit alike
            -- with the fog read's unseen strikes on it (ADR 0529), as a player unit's
            if not gameOver[g.charId] and M.greenPaid(st, g, gated) then
                greenDie = greenDie + M.either(die[g.id] or 0, st.fogPaid[g.id] or 0)
            end
        end
        local rank = { admitted = true, forfeits = #st.forfeited, fell_recruit = fellRecruit, complete = won,
                       progress = gain, green_die = greenDie, value = judged, game_over = 0,
                       max_exceed = 0, sum_exceed = 0, max_die = 0, sum_die = 0, hp_left = 0,
                       wear = 0, wear_unread = 0, key = table.concat(st.keys, " ") }
        -- `fog`, on the ways the plan does not end the chapter
        rank.fog = st.fogSum * (1 - won)
        st.protected = {}
        -- a unit's death in the plan: its counter's (score's fx.die, the chance the exchange
        -- kills it) and the phase's after it. The cap reads both: a counter that can kill is
        -- offered (Bot.candidates, `priced`), so it is the cap's to judge (ADR 0396). Where a
        -- way played the counter, its death is that way's; else it is spread over the ways.
        local played = {}
        for _, w in ipairs(ways) do
            for id in pairs(w.dead) do played[id] = true end
            for id in pairs(w.hp) do played[id] = true end
        end
        -- The fog read's unseen strikes (Bot.fogRead, st.fogBy) join it as a strike apart from
        -- the phase's, `1 - (1 - phase)(1 - fog)` (ADR 0529): the cap admits on it, the over-cap
        -- order and botrun's grading read it. Its own part is kept (`fog`) for the record.
        local function protect(u, hp)
            local o = st.fought[u.id] and st.fought[u.id].die or 0
            local fog = st.fogPaid[u.id] or 0
            -- the phase's and the counter's, summed, are a chance: at most 1 before the fog joins
            local bare = math.min(1, (die[u.id] or 0) + o)
            local d, branches = M.either(bare, fog), {}
            for i = 1, #ways do
                local p = wayP[i] or 0
                if p > 0 then
                    local mine = (byWay[u.id] or {})[i] or 0
                    if played[u.id] then
                        if ways[i].dead[u.id] then mine = mine + p end
                    else
                        mine = mine + o * p
                    end
                    branches[#branches + 1] = { p = p, die = mine / p }
                end
            end
            if gameOver[u.charId] and o > 0 then overAll = M.either(overAll, o) end
            -- `counter`: the part of `die` that is the plan's own acts' counters, resolved by the
            -- enemy phase; botrun grades a later death given the unit lived through it (#737)
            st.protected[#st.protected + 1] = { id = u.id, charId = u.charId, die = d,
                                                counter = o, branches = branches, cap = cap,
                                                fog = fog > 0 and fog or nil,
                                                bare = fog > 0 and bare or nil }
            rank.hp_left = rank.hp_left + (hp - (taken[u.id] or 0))
        end
        for _, p in ipairs(planned) do
            if not start.phantoms[p.unit.charId] then protect(p.unit, p.hp) end
        end
        for _, g in ipairs(greens) do
            if gameOver[g.charId] then protect(g, g.hp) end
        end
        -- a recruit the plan Talks over is a player unit in the phase: protected, under the cap,
        -- as any blue (#766: vanilla Ch10's Amelia was Talked over by plans that read her no
        -- death; the replan just after read 0.65 to 0.95, and she died)
        for _, r in ipairs(recruited) do
            if not r.loadedBy then protect(r, r.hp) end
        end
        -- the owed recruits the plan leaves unTalked and not already protected: the playout
        -- judge counts their death (M.playoutRow), the rank's forfeit having priced it as lost[]
        st.pending = {}
        local taken = {}
        for _, r in ipairs(recruited) do taken[r.id] = true end
        for _, g in ipairs(greens) do
            if not gameOver[g.charId] and not taken[g.id] and (st.recruits[g.id] or st.loose[g.id]) then
                st.pending[#st.pending + 1] = { id = g.id, charId = g.charId }
            end
        end
        rank.game_over = overAll
        st.rank = rank
        admit(st)
    end

    -- the plans judged: the beam's best, the assault, and on a stalled board (opts.stalled:
    -- botrun saw this board before and no turn event can change it) each unit's best act that
    -- changes the board, the rest holding -- and there only a plan that changes it is played
    local stalled = opts and opts.stalled
    local finals = {}
    for i = 1, math.min(M.FINAL, #beam) do finals[#finals + 1] = { st = beam[i], kind = "beam" } end
    local baits = {}
    for _, boss in ipairs(bosses()) do
        local a, bait = assault(boss)
        baits[#baits + 1] = bait
        if a then finals[#finals + 1] = { st = a, kind = "assault", boss = boss } end
    end
    local have = {}
    for _, f in ipairs(finals) do have[planKey(f.st)] = true end
    -- `st` completed (every unit it leaves holding) and marked had, or nil when a plan with the
    -- same acts is had already or no unit took an act: offer()'s step, and the win's mirror's
    -- (ADR 0492), which judges its plans at once
    local function fresh(st)
        st = complete(st)
        local k = planKey(st)
        if st == start or have[k] then return nil end
        have[k] = true
        return st
    end
    -- one more plan for the rank to judge: `st` as `kind`, when fresh
    local function offer(st, kind)
        st = fresh(st)
        if st then finals[#finals + 1] = { st = st, kind = kind } end
    end
    for _, bait in ipairs(baits) do offer(bait, "bait") end
    local adv = advance(have)
    if adv then finals[#finals + 1] = { st = adv, kind = "advance" } end
    -- the rest of the plan in hand (opts.rest, botrun's on a replan): its acts as this board
    -- still offers them, in order, kept where they still fit as the mend keeps a plan, the
    -- units it leaves holding. The beam keeps only what scores well act by act, so a replan
    -- could lose a plan already found and judge only worse ones (vanilla Ch6 seed 1001 turn 4:
    -- a counter hit Eirika, the replan judged 4 plans, every one 30.8% or more to end the
    -- game; the rest of the plan in hand, replayed on that board, lost no lord).
    -- An act the rest's own earlier acts make possible (a tile a kill frees, a room a door
    -- opens) is offered on the board those acts leave (menusFor's re-listing), as the beam
    -- offers it: read off the board's menus alone, every act past the rest's first kill was
    -- dropped (vanilla Ch14 s4002 attempt 2, turn 5: the replan's rest kept 6 of 12 acts, losing
    -- the strike that freed L'Arachel's Talk tile and the Talk itself; ADR 0543).
    local rest = opts and opts.rest
    if rest and #rest > 0 then
        local byKey = offeredByKey(cands)
        local st, kept = start, 0
        for _, k in ipairs(rest) do
            local o = byKey[k]
            if not o and st.changeKey then
                menusFor(st)
                o = (relistedOffers[st.changeKey] or {})[k]
            end
            if o then readied(o.a) end   -- a spare is read only once a plan takes it
            local n = o and extend(st, o.a, o.uid, true)
            if n then st, kept = n, kept + 1 end
        end
        if kept > 0 then offer(st, "rest") end
    end
    -- the Seize, whenever the game offers it, the rest holding (#510 fwd1 item C, ADR 0403): the
    -- beam keeps what scores well act by act and can cut the one plan the rank puts first once
    -- the goals' rows are stalled (vanilla Ch8, run fwd1c2, campaign 4004 attempt 10: the Seize
    -- offered for 11 player phases, the four beam plans judged all waits over the cap, and the
    -- win taken only when the lord was the last unit left to act; another attempt never took
    -- it). Whether to take it is the rank's call (forfeits first); the beam only decides what
    -- the rank gets to see. So when every other judged plan is over the cap and the Seize plan
    -- is admitted, the Seize is played even though it forfeits a feasible goal: a win under the
    -- cap beats a plan that risks a death (M.outranks: admitted first)
    for _, c in ipairs(cands) do
        for _, x in ipairs(c.acts) do
            local n = x.act == "seize" and extend(start, x, c.unit.id)
            if n then offer(n, "seize") end
        end
    end
    -- each goal's act the game offers (#510 fwd1 item D, ADR 0405): the Seize's step above, for
    -- a Talk, a chest and a Visit. The beam decides which plans the rank judges, and cut the
    -- one act that takes an open goal (vanilla Ch9, campaign 4006 turn 11: the lord's Talk to
    -- the recruit offered and in none of the 8 plans judged; she left the map that enemy
    -- phase). So a ledger goal whose act is offered and in no plan above gets one: the act (the
    -- best by its own score, where more than one unit or tile offers it), then the first plan's
    -- other acts where they still fit, as the mend keeps a plan. Every row counts, whatever its
    -- status: the ledger lists what is still to get, and the game offering the act is the
    -- proof it can be taken now. Beside it, the act alone, every other unit holding (`lone`,
    -- #510 item E1). An ordering only: the rank decides.
    local open = {}
    for _, r in ipairs(ledger) do open[r.id] = true end
    do
        local held, bestFor, ids = {}, {}, {}
        for _, f in ipairs(finals) do
            for id in pairs(f.st.took) do held[id] = true end
        end
        for _, c in ipairs(cands) do
            for _, x in ipairs(c.acts) do
                -- a strike on a looter is its loot goal's act (score's fx.took, at a kill)
                local id = takesGoal(x) or (x.act == "attack" and start.loots[x.targetId])
                if id and open[id] and not held[id] then
                    local b = bestFor[id]
                    if not b then ids[#ids + 1] = id end
                    if not b or betterOwn(x, b.a) then
                        bestFor[id] = { a = x, uid = c.unit.id }
                    end
                end
            end
        end
        table.sort(ids)
        local first = finals[1] and finals[1].st
        for _, id in ipairs(ids) do
            local b = bestFor[id]
            local alone = extend(start, b.a, b.uid)
            if alone then
                local st = rebuild(alone, first and first.acts or {}, function(x)
                    if x.unitId == b.uid then return false end
                end)
                offer(st, "goal")
                -- and alone, every other unit holding (#510 item E1): the first plan's other
                -- acts can put the act over the cap by themselves (vanilla Ch9, campaign 4006
                -- turn 11: the Talk plan read 87.2%, all of it another unit's attack across
                -- the map; the Talk alone read 30.8%). offer() drops it when it is the same plan.
                offer(alone, "lone")
            end
        end
    end
    -- The Summon (army growth): the beam scores a Summon at nothing of its own -- what the
    -- Phantom draws off our units is the judged phase's to read, with the Phantom standing --
    -- so it is offered as plans, as a goal's act is: each Summoner's M.SUMMON_PLANS best Summons
    -- by the act's own score, the beam's best plan's other acts kept where they still fit (the
    -- Phantom's tile and the Summoner's own act aside). The rank judges them with the rest.
    do
        local first = finals[1] and finals[1].st
        for _, c in ipairs(cands) do
            local list = {}
            for _, x in ipairs(c.acts) do
                if x.act == "summon" then list[#list + 1] = x end
            end
            table.sort(list, betterOwn)
            for i = 1, math.min(M.SUMMON_PLANS, #list) do
                local alone = extend(start, list[i], c.unit.id)
                if alone then
                    offer(rebuild(alone, first and first.acts or {}, function(x)
                        if x.unitId == c.unit.id then return false end
                    end), "summon")
                end
            end
        end
    end
    if stalled then
        for _, c in ipairs(cands) do
            local pick
            for _, x in ipairs(c.acts) do
                if x.act ~= "wait" or x.move.x ~= c.unit.x or x.move.y ~= c.unit.y then
                    local n = extend(start, x, c.unit.id)
                    if n and (not pick or n.score > pick.score) then pick = n end
                end
            end
            if pick then finals[#finals + 1] = { st = complete(pick), kind = "unstall" } end
        end
    end
    local best
    -- every plan judged, for the run's trace: its acts, its score and where it came from; and
    -- the plans themselves, with whether a stalled board lets each be played
    local considered, judgedPlans, playable = {}, {}, {}
    -- The decision's admission stage (ADR 0517): 1 while any plan the game lets be played passes
    -- the wear-inclusive read, else 2. Moving it only re-picks every plan's stage from the
    -- verdicts admit() kept for both, so none is read again against a later idle rule or best.
    -- Stage 3 (ADR 0529) where no plan passes stage 2 but one does with the fog read taken out:
    -- the fog is a spread estimate over unseen tiles, so a plan over the cap for it alone is
    -- admitted before any falls back; inside the stage the fog still counts in each death
    -- (`max_die`, `sum_die`). With none admitted there either, stage 2 stands and the fallback's
    -- order (its numbers, the fog in them) is the one before ADR 0529.
    local function restage()
        local any = {}
        for _, j in ipairs(judgedPlans) do
            if j.ok then
                for k = 1, 3 do any[k] = any[k] or j.st.rank["admitted" .. k] end
            end
        end
        local want = any[1] and 1 or any[2] and 2 or any[3] and 3 or 2
        if want ~= stage then
            stage = want
            for _, j in ipairs(judgedPlans) do settle(j.st) end
        end
    end
    local function pick()
        local was = idleOn
        idleOn = false
        for _, j in ipairs(judgedPlans) do
            if opts and opts.idle and j.ok and advancing(j.st) then idleOn = true end
        end
        if idleOn ~= was then
            for _, j in ipairs(judgedPlans) do admit(j.st) end
        end
        restage()
        local ranks = {}
        for i, j in ipairs(judgedPlans) do ranks[i] = j.st.rank end
        local i = M.rebase(ranks, function(k) return judgedPlans[k].ok end, cap)
        best = i and judgedPlans[i].st
    end
    -- what the beam knew of a plan before the judge, for the trace (#510, the cheap screen's
    -- offline test): its acts' summed score, and over its acts' standing exposure (exposureRisk: the
    -- enemies that reach the tile) at the plan's final kills and HP, the likeliest death and the
    -- summed chance. The beam scored each act at the kills and HP when it was added, so an
    -- early act here can read lower than it scored: the judge's view, which a screen must match.
    local function screen(st)
        local most, sum = 0, 0
        for _, a in ipairs(st.acts) do
            local die = (exposureRisk(a, st.hp[a.unitId] or a.unitHp, st.gone, odds))
            local dDie = (setDown(a, st.gone))   -- a Drop's unit set down, the risk's own term
            most = math.max(most, die, dDie)
            sum = sum + die + dDie
        end
        local function r4(x) return math.floor(x * 1e4 + 0.5) / 1e4 end
        return { base = r4(st.base), max_die = r4(most), sum_die = r4(sum) }
    end
    -- The wear (ADR 0421, 0495): a unit the judged phase strikes that the turn after cannot
    -- heal back to the HP it has now (judge's st.worn) is read on M.WEAR enemy phases, its HP
    -- carried from each into the next, with what the army can heal it by each turn between
    -- (st.wearHeals). The second is played by the game's AI after our army's reply
    -- (sight.nextPhase), in which the worn units make no kill and step out of reach, as the
    -- bot's own turn would retreat them (ADR 0496); each one past it is taken as the second
    -- again. The second phase's AI chooses on the unhealed HP: the heal is counted on its
    -- strikes, not played. Its chance to die is that of dying in any of them: each way the next
    -- phase went (judge's
    -- st.outcomes, on that way's HP: st.hitOf), the same ways its own death is read over, then
    -- the later phases' strikes on what is left. A unit whose death ends the game adds its
    -- later death to the game over, as the lookahead's second phase does. What it reads is
    -- recorded (the plan's `wear`, its `die`, `capWear`): stage 1 of admission reads it, stage 2
    -- and the over-cap order do not (ADR 0515, 0517).
    -- Only such a unit takes the later phases here: any other the turn between heals back,
    -- and the hold is no reading (ADR 0389's amendment of 2026-11-08). One
    -- sight.nextPhase call a plan, within its own budget beside the lookahead's: M.WEAR_DECISION
    -- a decision and opts.budget.wear left of M.WEAR_ATTEMPT. A plan past it keeps the one-phase
    -- reading and is counted (`wear_skipped`): botrun records a wear_budget anomaly.
    -- The mend does not try such a unit's other acts for the wear alone: tried, it lost
    -- vanilla Ch5x's two chests and its clean clear (runs wr5 and wn5, #510).
    -- Every second phase, the wear's and the lookahead's, is read after our army's reply
    -- (sight.nextPhase's `reply`; ADR 0389's amendment of 2026-11-17). opts.reply = "hold"
    -- (PT_REPLY=hold) reads it with our units holding instead, the control it replaced
    local replyOn = not (opts and opts.reply == "hold")
    local wearCalls, wearCpu, wearSkipped = 0, 0, 0
    local wearRoom = math.min(M.WEAR_DECISION, (opts and opts.budget or {}).wear or M.WEAR_ATTEMPT)
    local function wear(st)
        if not (sight.nextPhase and st.worn and #st.worn > 0) or seizesIn(st) then return end
        if wearCalls >= wearRoom then
            wearSkipped = wearSkipped + 1
            -- its later death is unknown, not none: recorded (`wear_unread`), and it passes
            -- no wear read, so only stage 2 admits it (ADR 0517)
            st.rank.wear_unread = 1
            admit(st)
            return
        end
        local clock = os.clock()
        local worn = {}
        for _, id in ipairs(st.worn) do worn[id] = true end
        -- the worn units make no kill in the army's reply: they step out of reach (ADR 0496)
        local r = sight.nextPhase(M.staged(st), replyOn, worn)
        wearCalls = wearCalls + 1
        cost.area_positional = cost.area_positional + (r.areaPositional or 0)
        cost.area_truncated = cost.area_truncated + (r.areaTruncated or 0)
        cost.unjoined = math.max(cost.unjoined, r.unjoined or 0)
        cost.unloaded = math.max(cost.unloaded, r.unloaded or 0)
        -- the lookahead's second phase for this plan is this same call, the worn units stepping
        -- in its reply too (ADR 0496): kept for it
        st.wearNext = r
        st.wornRead = worn
        local seconds = r.outcomes or { { p = 1, strikes = r } }
        -- per unit, its death in the next phase (one) and in all M.WEAR (all3), each way's
        local one, all3 = {}, {}
        for _, o1 in ipairs(st.outcomes) do
            local units = {}
            for _, u in ipairs(st.hitOf[o1.way]) do
                if worn[u.id] then units[#units + 1] = u end
            end
            local first = #units > 0 and struckIn(o1.strikes, units)
            for _, u in ipairs(units) do
                one[u.id] = (one[u.id] or 0) + o1.p * first[u.id].d
                local heals = st.wearHeals[u.id] or {}
                for _, o2 in ipairs(seconds) do
                    -- the next phase, then each turn's heal (ADR 0495) before the phase after
                    -- it; the phases past the second are the second's strikes on it again, each
                    -- only while its striker has outlived our counters before it
                    local all, again = {}, {}
                    for _, s in ipairs(o1.strikes) do all[#all + 1] = s end
                    -- the game's order: the phase's blows, the trap tick (after the greens), the
                    -- turn's heal, then the next phase's blows: struckIn is given the unit with no
                    -- trap (notrap), which it would put after the last
                    withTrap(all, u.trapBlows, u.id)
                    local function healed(turn)
                        if (heals[turn] or 0) > 0 then
                            all[#all + 1] = { target = u.id,
                                              takenDist = { heal = heals[turn], maxhp = u.maxhp } }
                        end
                    end
                    -- read on this way's HP and heals, not the copy's: a blow that killed in
                    -- the copy is its least killing damage (sight.uncapped)
                    for _, s in ipairs(o2.strikes) do
                        if s.target == u.id then
                            again[#again + 1] = { target = s.target, felled = s.felled,
                                                  takenDist = uncapped(s) }
                        end
                    end
                    for phase = 2, st.wearFor[u.id] do
                        healed(phase - 1)
                        for _, s in ipairs(again) do
                            if phase == 2 then
                                all[#all + 1] = s
                            else
                                local left = (1 - (s.felled or 0)) ^ (phase - 2)
                                local later = { [0] = 1 - left }
                                for d, p in pairs(s.takenDist) do later[d] = (later[d] or 0) + p * left end
                                all[#all + 1] = { target = u.id, takenDist = later }
                            end
                        end
                    end
                    all3[u.id] = (all3[u.id] or 0) + o1.p * o2.p * struckIn(all, { notrap(u) })[u.id].d
                end
            end
        end
        local any, lives, wearSum = false, 1, 0
        -- where the reply stepped each worn unit (the trace's read of the wear, below)
        local stepOf = {}
        for _, sp in ipairs((r.reply or {}).steps or {}) do stepOf[sp.unit] = sp end
        for _, pr in ipairs(st.protected) do
            local more = math.max(0, (all3[pr.id] or 0) - (one[pr.id] or 0))
            -- each unit this wear read, kept on the trace even when it adds nothing: its next
            -- phase's death, its death through every phase read, the HP the reply begins the
            -- second at, and the tile it stepped to (#764: a trainee the wear read as safe died).
            -- A plan the wear did not read (none worn, a Seize, past its budget) has none
            if worn[pr.id] then
                local sp = stepOf[pr.id]
                pr.wear_read = { one = one[pr.id] or 0, all = all3[pr.id] or 0,
                                 hp = (r.hp or {})[pr.id],
                                 step = sp and { x = sp.x, y = sp.y } or nil }
            end
            if more > M.DUST then
                wearSum = wearSum + more
                pr.wear, pr.phases = more, st.wearFor[pr.id]
                pr.die, any = math.min(1, pr.die + more), true
                pr.capWear = pr.die   -- stage 1's reading (ADR 0517)
                -- `more` is the chance it lives through the next phase and dies after; the game
                -- over already holds the next phase's, so it takes the later death given that
                -- one lived (#629 re-review: unconditioned, a lord's game over read below its death)
                local lived = 1 - (one[pr.id] or 0)
                if gameOver[pr.charId] then
                    lives = lives * (lived > M.DUST and math.max(0, 1 - more / lived) or 1)
                end
            end
        end
        st.rank.game_over = 1 - (1 - st.rank.game_over) * lives
        -- the rank's numbers again, the next phase's own kept (`first_*`, `capDie`): over the
        -- cap the next phase still ranks first (ADR 0389's amendment), and stage 2 of admission
        -- reads it alone (ADR 0515, 0517). `predict` stays the next phase's: botrun grades each phase against
        -- the plan made just before it
        st.rank.wear = wearSum
        if any then admit(st) end
        wearCpu = wearCpu + (os.clock() - clock)
    end
    -- A plan whose act loads a remembered arrival (#849): the phase stands it on the first tile of
    -- its shortlist (sight's M.safestTiles: the fewest reds reaching, a count, not their blows).
    -- Where it may die there, the plan is judged again with it on each other shortlisted tile
    -- (sight.LOAD_SHORTLIST, the k-th of each arrival's list together), and keeps the reading
    -- where its death is least (the first on a tie): one strong red's tile no longer reads a
    -- death where two weak ones' would leave it alive. A plan with no load is judged once.
    local function judgeLoads(st)
        st.loadPick = nil
        judge(st)
        local function arrivalDie()
            local d = 0
            for _, p in ipairs(st.predict or {}) do
                if p.loaded then d = d + (p.die or 0) end
            end
            return d
        end
        local n, best, pick = st.loadChoices or 1, arrivalDie(), 1
        if n <= 1 or best <= M.DUST then return end
        for k = 2, n do
            st.loadPick = k
            judge(st)
            local d = arrivalDie()
            if d < best - M.DUST then best, pick = d, k end
            if best <= M.DUST then break end
        end
        if st.loadPick ~= pick then
            st.loadPick = pick
            judge(st)
        end
    end
    local function consider(st, kind)
        if now then now.stage, now.judged = "judge " .. kind, #considered end
        local before, phases = screen(st), cost.phases
        judgeLoads(st)
        wear(st)
        st.outcomes, st.hitOf = nil, nil   -- the wear's alone: not kept on every judged plan
        st.kind = kind
        before.phases = cost.phases - phases   -- the enemy phases this plan's judge played
        local c = { judged = st.judged, acts = st.keys, kind = kind, rank = st.rank,
                    seizes = seizesIn(st) or nil, weights = st.weights, screen = before }
        considered[#considered + 1] = c
        judgedPlans[#judgedPlans + 1] = { st = st, ok = not stalled or changes(st) }
        restage()
        playable[c] = judgedPlans[#judgedPlans].ok
    end
    for _, f in ipairs(finals) do consider(f.st, f.kind) end
    -- The reseat (#764 R8 item 3, ADR 0503): an assault over the cap is judged again without
    -- the striker whose death reads worst over it. The assault seats the heaviest blows first,
    -- so a fragile hard hitter put it over the cap while lighter strikers within it could kill
    -- the boss together: vanilla Ch16 s4009 a2 (replay `k764k`), Myrrh (charId 0x1E) read 0.155
    -- at Orson (0x6D), Ephraim, Gerik and Saleh 0.011, 0.013 and 0, and the army waited beside
    -- him for 33 turns. One more plan for the rank each time, no ban and no weight (ADR 0396).
    -- The death is the admission's (readOf, the decision's stage): the striker's counter and
    -- the phase's strikes alike. It stops once a plan is under the cap, fewer than two
    -- strikers are left, the build was judged already, or a rebuild leaves the plan's worst
    -- death no lower: a death that is not the strikes' (a second boss's phase) is not shed by
    -- dropping strikers one by one, and each try costs a judged phase. So at most one plan per
    -- striker, per refused assault.
    -- the worst death a judged plan admits, over every protected unit
    local function worstDie(st)
        local most = 0
        for _, pr in ipairs(st.protected) do most = math.max(most, readOf(pr)) end
        return most
    end
    for _, f in ipairs(finals) do
        if f.kind == "assault" then
            local st, without = f.st, {}
            while not st.rank.admitted do
                local seated, worst, most = {}, nil, nil
                for _, a in ipairs(st.acts) do
                    if a.act == "attack" and a.targetId == f.boss.id then seated[a.unitId] = true end
                end
                for _, pr in ipairs(st.protected) do
                    local d = readOf(pr)
                    if seated[pr.id] and not M.admits(d, capOf(pr.charId)) and (not most or d > most) then
                        worst, most = pr.id, d
                    end
                end
                if not worst then break end
                without[worst] = true
                local n = assault(f.boss, without)
                n = n and fresh(n)
                if not n then break end
                consider(n, "assault")
                if worstDie(n) >= worstDie(st) then break end
                st = n
            end
        end
    end
    pick()   -- the plan the mend starts from; once more after the mends
    -- A mirror of the best plan (ADR 0492, #764 After R6 item 4): each unit that takes a death
    -- the plan should not have (`takes`: its act, the Seize or a strike on one of `ends`; or its
    -- counter, `struck(st)`: the units whose counter fells one of `ends` in the judged phase)
    -- stands out of reach of every unit in `ends`: its own act when that takes nothing and ends
    -- out of reach, else its best act by its own score that does (the same strike from a tile
    -- out of reach, or its hold or retreat, which every menu keeps); else holding. Two plans:
    -- those acts with the best plan's other acts kept where they fit, and those acts alone,
    -- every other unit holding (the other acts can put the plan over the cap by themselves:
    -- vanilla Ch8, turn 17, unit 16's attack read 63%). A unit in reach strikes one target a
    -- way: with that one moved out it strikes the next (vanilla Ch10 s4002 a2, R6 turn 7:
    -- Amelia struck Franz in every way, and Seth's strike from (2,19) was the next in her reach),
    -- so the units a mirror's own judged phase shows taking it are moved too, and it is built
    -- again, up to M.MIRROR_ROUNDS times. Whether to play one is the rank's call (forfeits
    -- first).
    local function mirror(base, kind, ends, takes, struck)
        local reaches = {}
        for _, id in ipairs(sortedKeys(ends)) do
            if sight.threat then reaches[#reaches + 1] = sight.threat(byId[id]) end
        end
        local function inReach(x, y)
            for _, r in ipairs(reaches) do
                if r(x, y) > 0 then return true end
            end
            return false
        end
        local menuOf = {}
        for _, m in ipairs(menusFor(base)) do menuOf[m.unit.id] = m.acts end
        local function away(x)
            local at = endTile(x)
            return not takes(x) and not inReach(at.x, at.y)
        end
        local mine = {}
        for _, x in ipairs(base.acts) do mine[x.unitId] = x end
        local movers = {}
        -- the units of judged plan `st` that take a death of `ends`, added; whether any is new
        local function take(st)
            local more = false
            for id in pairs(struck(st)) do
                if not movers[id] then movers[id], more = true, true end
            end
            for _, x in ipairs(st.acts) do
                if takes(x) and not movers[x.unitId] then movers[x.unitId], more = true, true end
            end
            return more
        end
        local function leaveMovers(x)
            if movers[x.unitId] then return false end
        end
        take(base)
        for _ = 1, M.MIRROR_ROUNDS do
            local acts = {}
            for _, id in ipairs(sortedKeys(movers)) do
                local pick = mine[id] and away(mine[id]) and mine[id] or nil
                if not pick then
                    for _, x in ipairs(menuOf[id] or {}) do
                        if away(x) and (not pick or betterOwn(x, pick)) then pick = x end
                    end
                end
                if pick then acts[#acts + 1] = pick end
            end
            local moved, more = rebuild(start, acts), false
            for _, st in ipairs({ rebuild(moved, base.acts, leaveMovers), moved }) do
                st = fresh(st)
                if st then
                    consider(st, kind)
                    more = take(st) or more
                end
            end
            if not more then break end
        end
        pick()
    end
    -- The mirror of the win (ADR 0405, widened by ADR 0492): while a ledger goal is feasible and
    -- the plan the rank would play may end the chapter and forfeits a goal, plans that decline
    -- the win. Every plan judged took
    -- the Seize (vanilla Ch8, campaign 4001 turn 16: all 6, forfeiting two chests the thief had
    -- neared every turn), or may kill the boss (vanilla Ch13, #764 After R6 item 3: on turn 4
    -- every plan judged ended the chapter at 0.86-1.0 before Cormag's Talk, by Seth's strike on
    -- Aias or by the counters of the units left in his reach), so the rank's first key had
    -- nothing to choose between. Read after the judge, which alone knows a counter's kill
    -- (`winStruck`). The units whose death is the win, read on the best plan: the boss; on a
    -- Rout every red that plan kills. Their reach counts though the best plan kills them: the
    -- mirror leaves those strikes out, so they stand in its enemy phase. On a Rout that is wider
    -- than the one last kill, and safe: no strike the mirror keeps ends it. A stalled row asks
    -- for none: it no longer holds the win (ADR 0403).
    do
        local feasible = false
        for _, r in ipairs(ledger) do feasible = feasible or r.status == "feasible" end
        local base = feasible and best and material(best.rank.complete)
            and best.rank.forfeits > 0 and best
        if base then
            local ends = {}
            for _, id in ipairs(sortedKeys(byId)) do
                if winByDeath(base, id) then ends[id] = true end
            end
            mirror(base, "nowin", ends, function(x)
                return x.act == "seize" or (x.act == "attack" and ends[x.targetId] == true)
            end, function(st) return st.winStruck or {} end)
        end
    end
    -- The mirror of an early door (#764 After R6 item 5, #766): while the plan the rank would
    -- play opens a door memory says brings reds before its release is staged (Bot's releasesOf:
    -- its strikers, or the talker of the recruit it brings, not yet in reach), and forfeits for
    -- it, that plan with the door left shut. Its acts past the door need the door's change and
    -- drop out (extend holds an act to its `needs`); the opener waits where it would have
    -- opened it. Vanilla Ch14 s4007 a3 (`i766d`, turn 4): L'Arachel stood 7 moves from
    -- Rennac's one free Talk tile with 6 to move, every plan judged opened the (22,17) door, so
    -- the forfeit had nothing to choose between, and he ran. One more plan for the rank
    -- (forfeits first), no ban (ADR 0396, 0494).
    do
        local shut = {}
        if best and best.rank.forfeits > 0 then
            for _, r in ipairs(ctx.releases or {}) do
                if not r.staged and best.opened[r.key] then shut[#shut + 1] = r end
            end
        end
        local function shuts(x)
            for _, r in ipairs(shut) do
                if x.door.x == r.x and x.door.y == r.y then return true end
            end
            return false
        end
        if #shut > 0 then
            -- the opener waits on the tile it would have opened the door from (the door act's
            -- move): left to complete(), its safest hold may be the tile a talker waits on for
            -- the door (`k766b`: the opener held on L'Arachel's spot)
            local keep = {}
            for _, x in ipairs(best.acts) do
                if x.act == "door" and shuts(x) then
                    local w = copy(x)
                    w.act, w.door, w.why = "wait", nil, "hold"
                    keep[#keep + 1] = w
                else
                    keep[#keep + 1] = x
                end
            end
            local st = fresh(rebuild(start, keep))
            if st then
                consider(st, "shut")
                pick()
            end
        end
    end
    -- the best plan judged, mended where the judge finds it may lose someone: each such unit,
    -- the likeliest to die first, tries every other act of its menu, the rest of the plan kept
    -- where it still fits. The beam ranks acts by their own score, so a plan where one unit
    -- steps elsewhere for its own sake can lose to that unit's best act in every slot (ch02
    -- turn 5: the four plans judged all left Marty to two Brigands). A green unit has no menu:
    -- it tries instead the player acts that could save it, one ending beside it (a block) or
    -- striking an enemy that strikes it. A recruit our counter may kill tries the acts of the
    -- units it strikes.
    -- With no plan under the cap, or the best still robbed or felling a recruit (below), the mend goes again from the plan it found, up to
    -- M.MEND_ROUNDS rounds, so more than one unit may change (#510 PR A): one round changed one
    -- unit, and two units each over the cap where they stood stayed a fallback.
    -- whether the plan forfeits a theft the mend can try to undo ("stolen:<id>"): a round that
    -- took the plan under the cap with the robbed unit left beside its thief is not the last
    -- (vanilla Ch16, replay i730g: Eirika's mend took the plan under the cap with Colm still
    -- robbed, and his own mend, tried from the over-cap base, stayed over it)
    -- (or robs a holder of its last chest opener, st.lockThieves: the same mend, ADR 0483)
    local function robbed(st)
        for _, f in ipairs(st.forfeited or {}) do
            if f:match("^stolen:") then return true end
        end
        return next(st.lockThieves or {}) ~= nil
    end
    -- whether our counter may fell a recruit in the plan, or the phase kill a unit its act loads
    -- (#849): the same (ADR 0487; vanilla Ch10 s4005
    -- a1, replay t730a, turn 5: the first round, from the beam's over-cap plan, took the plan under
    -- the cap with Franz striking from Amelia's reach holding the lance that kills her, and the
    -- strike holding his sword was tried only from the over-cap base). A recruit no act spares
    -- costs one more round, no more: a round that changes nothing ends the mend (`best == base`)
    local function fells(st)
        for _, p in ipairs(st.predict or {}) do
            if (p.recruit or p.loaded) and p.die > M.DUST then return true end
        end
        return false
    end
    -- (a robbed plan whose round changed nothing still stops: `best == base` below)
    for round = 1, M.MEND_ROUNDS do
        if not best or (round > 1 and best.rank.admitted and not robbed(best) and not fells(best)) then
            break
        end
        local base, menuOf, risky = best, {}, {}
        -- the menus on the board the plan being mended leaves (menusFor): a unit at risk may
        -- try a doorway or a freed tile its plan's door or kill opens; extend's `needs` check
        -- drops such an act once the rebuild no longer holds that change
        local baseMenus = menusFor(base)
        for _, m in ipairs(baseMenus) do
            local mine = {}
            for _, a in ipairs(m.acts) do mine[#mine + 1] = { uid = m.unit.id, a = a } end
            menuOf[m.unit.id] = mine
        end
        -- the menu entries of the units `ids`, in order
        local function entriesOf(ids, out)
            out = out or {}
            for _, id in ipairs(ids) do
                for _, t in ipairs(menuOf[id] or {}) do out[#out + 1] = t end
            end
            return out
        end
        local function tries(p)
            if p.recruit then
                -- a recruit has no player menu: the units it strikes try their own act in the
                -- plan holding the weapon whose counter spares it (Bot.sparingTwin: the menus'
                -- "gentle" acts are capped, and the cap can cut the twin of the act the plan
                -- chose), then their menus (out of its reach, or the gentle acts, #730)
                local out, struck = {}, {}
                for _, id in ipairs(p.struck) do struck[id] = true end
                for _, a in ipairs(Bot.sparingTwin and base.acts or {}) do
                    local u = struck[a.unitId] and byId[a.unitId]
                    local twin = u and Bot.sparingTwin(ctx, u, a)
                    if twin then
                        annotate(twin, u)
                        out[#out + 1] = { uid = a.unitId, a = twin }
                    end
                end
                return entriesOf(p.struck, out)
            end
            if p.joined then
                -- a recruit the plan Talks over has no act of its own in it: the talker's
                -- other acts are its way out, the Talk not made this turn (vanilla Ch10 s4005:
                -- every plan judged Talked Amelia into the reds' reach at 0.94, and she died).
                -- Its other Talks over her stay in: the talker's Canto tile after the Talk can
                -- be what shields her (s4005 a2, turn 10: the mend's swap to a Talk with Canto
                -- to (4,21) was the one plan under the cap)
                local talkers = {}
                for _, a in ipairs(base.acts) do
                    if a.act == "talk" and a.targetId == p.joined then
                        talkers[#talkers + 1] = a.unitId
                    end
                end
                return entriesOf(talkers)
            end
            if p.thieves then
                -- a robbed unit: its own other acts (out of the thief's reach), then the Trades
                -- that hand its item to a teammate (Bot.handoffsFor, ADR 0483: its worth is the
                -- theft the judged phase no longer plays, so only here, where a theft is read),
                -- then every unit's strike on a thief that robs it (dead, it steals nothing):
                -- vanilla Ch16, replay i730h, turn 14: Colm cornered at (19,1), every tile of
                -- his robbed
                local out = {}
                for _, t in ipairs(menuOf[p.id] or {}) do out[#out + 1] = t end
                local u = Bot.handoffsFor and byId[p.id]
                for _, a in ipairs(u and Bot.handoffsFor(ctx, u, (base.stolen or {})[p.id]) or {}) do
                    annotate(a, byId[a.unitId])
                    out[#out + 1] = { uid = a.unitId, a = a }
                end
                for _, m in ipairs(baseMenus) do
                    if m.unit.id ~= p.id then
                        for _, a in ipairs(m.acts) do
                            if a.act == "attack" and a.targetId and p.thieves[a.targetId] then
                                out[#out + 1] = { uid = m.unit.id, a = a }
                            end
                        end
                    end
                end
                return out
            end
            if not (p.green or p.loaded) then return menuOf[p.id] or {} end
            -- a green, or a unit the plan's act loads (#849), has no menu: the acts that could
            -- save it, one ending beside it (a block) or striking an enemy that strikes it; a
            -- loaded one's loader tries its other acts first (the act made later, or elsewhere)
            local striker, out = {}, {}
            if p.loaded then
                for _, t in ipairs(menuOf[p.loaded] or {}) do out[#out + 1] = t end
            end
            for _, id in ipairs(p.strikers) do striker[id] = true end
            for _, m in ipairs(baseMenus) do
                for _, a in ipairs(m.acts) do
                    if Bot.distance(a.move.x, a.move.y, p.x, p.y) == 1
                        or (a.act == "attack" and a.targetId and striker[a.targetId]) then
                        out[#out + 1] = { uid = m.unit.id, a = a }
                    end
                end
            end
            return out
        end
        -- a green whose death spoils nothing is no reason to mend (#788, M.greenPaid). A unit's
        -- death is the one the cap reads: a protected unit's (Board.capDie, the fog in it, ADR
        -- 0529), a paid green's the phase's with its fog; a plan over the cap for its fog alone
        -- has its fogged unit try its other acts
        local capped = {}
        for _, pr in ipairs(base.protected or {}) do capped[pr.id] = Board.capDie(pr) end
        for _, p in ipairs(base.predict) do
            local d = capped[p.id] or M.either(p.die, (base.fogPaid or {})[p.id] or 0)
            if d > 0 and not p.phantom
                    and not (p.green and not M.greenPaid(base, p, gated)) then
                if d ~= p.die then p = setmetatable({ die = d }, { __index = p }) end
                risky[#risky + 1] = p
            end
        end
        -- a unit a spoiling theft robs in the plan ("stolen:<id>", Goals.forfeited) tries its
        -- other acts too, first: the forfeit ranks before any death, and the beam ranked its acts
        -- by their own score, which never sees the theft (vanilla Ch16, replay i730b: every plan
        -- judged kept Colm and the Knight Crest beside the thief, ADR 0475)
        for _, f in ipairs(base.forfeited or {}) do
            local id = tonumber(f:match("^stolen:(%d+)$"))
            if id then
                risky[#risky + 1] = { id = id, die = math.huge,
                                      thieves = (base.thieves or {})[id] or {} }
            end
        end
        -- a holder a thief robs of its last chest opener the same way, after the spoiled ones
        -- and before any death (its chests are lost in the ways it is robbed in, ADR 0483); a
        -- unit both spoiled and locked is tried once (`tried` below)
        for _, id in ipairs(sortedKeys(base.lockThieves or {})) do
            risky[#risky + 1] = { id = id, die = 2, thieves = base.lockThieves[id] }
        end
        -- a player unit whose counter may end the chapter (the boss striking it and dying)
        -- tries its other acts too: the beam cannot see that counter, so every plan it kept
        -- had Seth strike the boss and stand beside it (vanilla Ch5 attempt 8, turn 5)
        for _, id in ipairs(sortedKeys(base.winStruck or {})) do
            if menuOf[id] then risky[#risky + 1] = { id = id, die = base.winFell } end
        end
        table.sort(risky, function(x, y)
            if x.die ~= y.die then return x.die > y.die end
            return x.id < y.id
        end)
        -- each act tried once: two greens side by side, or a blue at risk beside a green, offer
        -- the same one again, and each try plays a whole enemy phase
        local mine, tried = {}, {}
        for _, a in ipairs(base.acts) do mine[a.unitId] = key(a) end
        local function leave(uid)
            return function(x)
                if x.unitId == uid then return false end
            end
        end
        for _, p in ipairs(risky) do
            for _, t in ipairs(tries(p)) do
                local k = key(t.a)
                local st
                if k ~= mine[t.uid] and not tried[k] then
                    if t.a.needs then
                        -- a re-listed act goes in right after the act that completes the
                        -- changes it needs, the rest of the plan after it (another unit may
                        -- take its tile otherwise); last only if it does not fit there
                        local cur, put = start, false
                        for _, x in ipairs(base.acts) do
                            cur = rebuild(cur, { x }, leave(t.uid))
                            if not put and holds(cur, t.a.needs) then
                                local n = extend(cur, t.a, t.uid, true)
                                if n then cur, put = n, true end
                            end
                        end
                        st = put and cur or extend(cur, t.a, t.uid, true)
                    else
                        st = extend(start, t.a, t.uid, true)
                        st = st and rebuild(st, base.acts, leave(t.uid))
                    end
                end
                tried[k] = true
                if st then
                    st = complete(st)
                    -- a later round: new with #510 PR A
                    st.newer = round > 1 or base.newer or nil
                    consider(st, "mend")
                end
            end
        end
        pick()
        if best == base then break end   -- no mend outranked the plan it started from
    end
    -- The mirror of a recruit's death (#764 After R6 item 4, #730): while the best plan forfeits
    -- a recruit our own blows may fell (our strike, recruitHit; our counter, the judge's
    -- `felled`), a plan where every unit that may fell her stands out of her reach. In R6's
    -- vanilla Ch10, Amelia (charId 18) died to our blows in all 9 unclean tries, never an
    -- enemy's: on the turn she died no admitted plan kept her, every one leaving Franz, Seth,
    -- Kyle or Lute where she strikes and dies to the counter; the one try that recruited her
    -- (s4005 a1) kept everyone out of her reach until her escort thinned, then Talked on turn 11.
    -- The mend moves one unit a round from the plan the rank puts first, so it stopped: every
    -- plan forfeited her alike, and the one that killed her for experience ranked first. Read
    -- after the mend, on the plan it leaves: before it the best can be over the cap and forfeit
    -- nothing (a Talk into the reds' reach), and the mend's admitted plans forfeit her (replay
    -- n730a, Ch10 s4002 a1 turn 8: every one kept Seth's strike from (2,18), and Franz killed her).
    do
        local ends, forfeits = {}, {}
        for _, f in ipairs(best and best.forfeited or {}) do forfeits[f] = true end
        local function forfeited(id)
            return forfeits[goalKey("recruit:" .. id)] or forfeits["owed:" .. id]
        end
        for _, p in ipairs(best and best.predict or {}) do
            if p.recruit and p.die > M.DUST and forfeited(p.id) then ends[p.id] = true end
        end
        for id, p in pairs(best and best.recruitHit or {}) do
            if p > M.DUST and forfeited(id) then ends[id] = true end
        end
        if next(ends) then
            mirror(best, "nofell", ends, function(x)
                return x.act == "attack" and ends[x.targetId] == true
            end, function(st)
                local out = {}
                for _, p in ipairs(st.predict or {}) do
                    if p.recruit and ends[p.id] and p.die > M.DUST then
                        for _, id in ipairs(p.struck) do out[id] = true end
                    end
                end
                return out
            end)
        end
    end
    -- The heal swap (ADR 0408): the best plan with each hurt unit it leaves waiting given its own
    -- heal on the tile the plan gives it (the one of its heals that gains most), judged as one
    -- more plan, kind "heal".
    -- The beam keeps the acts that score best on their own (a march first) and the mend tries
    -- other acts only for a unit at risk, so neither judges the heal of a unit held out of
    -- reach. A heal is swapped in where the plan gains by it as the judge reads it, on the
    -- plan's HP so far: its own score (W.heal for each HP restored, the same for each thrown
    -- away, counted up to the unit's max HP, ADR 0491) and the deficit it closes (W.taken for
    -- each HP restored, the judge's `short`). The deficit term leans the swap further to the
    -- bigger heal than the score alone: on a 36-HP unit an Elixir beats a 10-HP Vulnerary in the
    -- score below 13 HP, in the swap below about 17-18 (careful 18.2, even and bold 17.4). The rank
    -- decides between the plans.
    if best and Bot.mendsAt then
        local st = rebuild(start, best.acts, function(x, now)
            local u = x.act == "wait" and candOf(x.unitId) and candOf(x.unitId).unit or nil
            -- each of the unit's heals, read the same way; the one that gains most (first on a tie)
            local pick, most = nil, 0
            for _, h in ipairs(u and Bot.mendsAt(ctx, u, x.move) or {}) do
                h.why = "mend"
                -- the board and changes the wait it replaces was read on (menusFor)
                h.map, h.needs = x.map, x.needs
                annotate(h, u)
                local gain = math.min(h.amount, h.unitMaxHp - (now.hp[h.unitId] or h.unitHp))
                local gains = score(h, now, W, style, reads) + W.taken * gain
                if gains > most then pick, most = h, gains end
            end
            return pick
        end)
        st = complete(st)
        -- no heal fitted (none scored, or each lost its tile): no new plan to judge
        if planKey(st) ~= planKey(best) then
            consider(st, "heal")
            pick()
        end
    end
    -- The spare (#642): the best plan with each strike's cheaper weapon in its place (Bot's
    -- `spares`: the same target from the same tile), judged as one more plan, kind "spare";
    -- with two or more such strikes, also all of them swapped at once. The beam never sees a
    -- weapon's price, so this is where a Steel Lance's same kill outranks a Siegmund's: the
    -- price is in each judged plan's value, below the cap and the plan's progress.
    if best then
        -- each swap alone; then, with two or more strikes that have spares, each one's cheapest
        -- spare (the least useCost; slot order on a tie) all at once. With one such strike that
        -- plan is one of the swaps already, and judging it again would waste an enemy phase.
        local swaps, all, swapped = {}, {}, 0
        for i, a in ipairs(best.acts) do
            for _, b in ipairs(a.spares or {}) do
                swaps[#swaps + 1] = { [i] = readied(b) }
                if not all[i] then swapped = swapped + 1 end
                if not all[i] or (b.useCost or 0) < (all[i].useCost or 0) then all[i] = b end
            end
        end
        if swapped > 1 then swaps[#swaps + 1] = all end
        local was = planKey(best)
        for _, sw in ipairs(swaps) do
            local i = 0
            local st = complete(rebuild(start, best.acts, function()
                i = i + 1
                return sw[i]
            end))
            if planKey(st) ~= was then consider(st, "spare") end
        end
        if #swaps > 0 then pick() end
    end
    -- The lookahead (FR-017, FR-018): at an irreversible transition, the finalists (the best
    -- M.FINAL plans judged, by rank) each meet a second enemy phase, our army's reply played
    -- between (sight.nextPhase; it replaced the R-8 spike's hold). All of them or none: the
    -- calls it needs, one a finalist, within the decision's and the attempt's budget, else the
    -- original horizon, tagged `skipped`. A protected unit's death chance becomes that of dying
    -- in either phase, its branch-local first phase's kept, and the finalists are ranked again.
    local look = { calls = 0 }
    local fin   -- the finalists the lookahead ranks again (the trainee credit's `steered` reads them)
    if now then now.stage, now.judged = "lookahead", #considered end
    if best and sight.nextPhase then
        local idx = {}
        for i, j in ipairs(judgedPlans) do
            if j.ok then idx[#idx + 1] = i end
        end
        table.sort(idx, function(x, y)
            return M.outranks(judgedPlans[x].st.rank, judgedPlans[y].st.rank)
        end)
        fin = {}
        for i = 1, math.min(M.FINAL, #idx) do fin[i] = judgedPlans[idx[i]].st end
        look.trigger = M.triggers(fin, byId, ctx.threats, sight)
        -- the deep diagnostic (FR-019): this same second phase on every decision, whatever
        -- the board and the budget, so a replay can ask whether one more cycle saw the death
        local deep = opts and opts.diag == "deep"
        look.deep = deep or nil
        -- a unit the retry remembers losing is on the field (Timeline.lossesFrom): the second
        -- phase is read on every decision until the turn it died, as a player who lost it to a
        -- trap set a turn before looks further ahead for it (run tr764k: band 6's retry marched
        -- Amelia at 0% death on turn 2, every plan was over the cap on turn 3 at full HP, and she
        -- died as in the try before)
        if remembered and not look.trigger then
            for _, u in ipairs(board.units) do
                if u.onField and not u.dead and (u.faction == "blue" or u.faction == "green")
                        and remembered[u.charId] then
                    look.remembered = true
                end
            end
        end
        if look.trigger or deep or look.remembered then
            if look.trigger then cost.look.triggered = 1 end
            if look.remembered then cost.look.remembered = 1 end
            local budget = opts and opts.budget or {}
            -- a read for a remembered loss alone spends its own attempt budget
            -- (opts.budget.remembered), so a retry that reads one on every turn up to its death
            -- leaves the triggers theirs (a boss fight after it is still read)
            local attemptLeft = budget.attempt or M.LOOK_ATTEMPT
            if look.remembered and not look.trigger then
                attemptLeft = budget.remembered or M.LOOK_ATTEMPT
            end
            local room = deep and math.huge or math.min(budget.decision or M.LOOK_DECISION,
                                                        attemptLeft)
            -- a finalist that takes the Seize meets no second phase, as it met no first: the
            -- chapter is over (ADR 0405). It costs no call and stays a finalist, ranked again
            -- beside the others
            local asks = 0
            for _, st in ipairs(fin) do
                if not seizesIn(st) and not st.wearNext then asks = asks + 1 end
            end
            if asks > room then
                look.skipped = true
                cost.look.skipped_budget = 1
            else
                local clock = os.clock()
                -- one plan's second phase: its reading folded into its rank
                local function extend(st)
                    local r = {}
                    if st.wearNext then
                        -- the wear asked this phase (ADR 0421), its worn units stepping in the
                        -- reply (ADR 0496): no call
                        r = st.wearNext
                    elseif not seizesIn(st) then
                        r = sight.nextPhase(M.staged(st), replyOn)
                        look.calls = look.calls + 1
                        cost.area_positional = cost.area_positional + (r.areaPositional or 0)
                        cost.area_truncated = cost.area_truncated + (r.areaTruncated or 0)
                        cost.unjoined = math.max(cost.unjoined, r.unjoined or 0)
                        cost.unloaded = math.max(cost.unloaded, r.unloaded or 0)
                    end
                    -- the units the wear read (ADR 0421): their later phases are its reading,
                    -- the same second phase on each way's HP and the third, already in their
                    -- death and the game over
                    local wornRead = st.wornRead or {}
                    local second, lost, over, won = M.secondRead(r, st.phase.hit, struckIn,
                                                                 wornRead, endsIn(st), st.alive)
                    -- what the army's reply played there (sight.nextPhase's .reply): the
                    -- played plan's goes in its trace, so a death read safe can be checked
                    -- against the turn the read assumed
                    st.replied = r.reply
                    -- each unit's death in either phase, and what the rank reads of it: the
                    -- protected units' admission, the greens' summed death, the HP left, and
                    -- the judged score's price for each death and for the HP lost. Only the
                    -- rank (and `protected`) take the second phase: `judged` and `predict` stay
                    -- the next phase's, which botrun grades against the phase that follows
                    local rank, first = st.rank, {}
                    for _, p in ipairs(st.predict) do first[p.id] = p end
                    local protected = {}
                    -- the status trigger's read (ADR 0544): the strikes a Berserk or Sleep the
                    -- first phase lands takes part in, which the cap reads
                    local statused = M.statusLands(st.casts, byId)
                    local statusDie = statused and M.statusRead(r, st.phase.hit, struckIn, statused)
                        or {}
                    for _, pr in ipairs(st.protected) do
                        protected[pr.id] = true
                        pr.second = second[pr.id] or 0
                        -- the cap's reading stays the next phase's (ADR 0470, 0515), but for a
                        -- unit the retry remembers losing, whose cap reads both phases (ADR
                        -- 0514), and, a narrow amendment of ADR 0470, for the death a status the
                        -- first phase lands brings in the second (ADR 0544): a cast is no
                        -- irreversible step the plan takes, and without it the plan that walked a
                        -- unit into a Bishop's staff read 0 (vanilla Ch14 s4002 a4, turn 9). A
                        -- unit both remembered and statused reads both.
                        local remember = remembered and remembered[pr.charId]
                        local sd = statusDie[pr.id] or 0
                        if sd > 0 then pr.statusDie = sd end
                        if remember or sd > 0 then
                            local more = remember and M.either(pr.second, sd) or sd
                            pr.capWear = M.either(Board.capDieWear(pr), more)
                            pr.capDie = M.either(capDieOf(pr), more)
                            pr.remembered = remember or nil
                        end
                        if not wornRead[pr.id] then pr.die = M.either(pr.die, pr.second) end
                        rank.hp_left = rank.hp_left - (lost[pr.id] or 0)
                    end
                    for _, u in ipairs(st.phase.hit) do
                        local f = first[u.id]
                        local was = f and f.die or 0
                        local more = (1 - was) * (second[u.id] or 0)
                        -- a green is paid here as in the first phase: only when its death
                        -- spoils the clear (M.greenPaid, #788), in the value and the tie-break
                        local paid = not (f and f.green) or M.greenPaid(st, u, gated)
                        if paid then
                            rank.value = rank.value - loss(W, st, u.charId) * more
                        end
                        if u.maxhp then rank.value = rank.value - W.taken * (lost[u.id] or 0) end
                        if f and f.green and not protected[u.id] and paid then
                            rank.green_die = rank.green_die + more
                        end
                    end
                    rank.game_over = M.either(rank.game_over, over)
                    -- the win the second phase reads (#641): a turn later, so worth GAMMA of
                    -- the first phase's, through the goals' own term (goalTerm) on the
                    -- chance the first phase leaves the chapter open. Without it a bait whose
                    -- counters only wound the boss is worth its HP lost and nothing more.
                    -- `judged` and `goalWorth` stay the first phase's (they add up: botrun
                    -- grades them on the phase that follows); the record keeps this one apart
                    -- (`lookWin`), its rows and what it adds to the rank's value
                    if won > M.DUST then
                        local rows = {}
                        local later = goalTerm(st, st.alive, st.felled, rows,
                                               M.either(st.winFell, Goals.GAMMA * won))
                        rank.value = rank.value + later - st.goalNow
                        st.lookWin = { won = won, gain = later - st.goalNow, worth = rows }
                    end
                    admit(st)
                    restage()
                    st.extended = true
                end
                for _, st in ipairs(fin) do extend(st) end
                -- the one best progress (pick()'s `behind`) over every judged plan's rank
                local ranks = {}
                for i, j in ipairs(judgedPlans) do ranks[i] = j.st.rank end
                local function rebase()
                    M.rebase(ranks, function(k) return judgedPlans[k].ok end, cap)
                end
                local function bestOf()
                    rebase()
                    local b = fin[1]
                    for _, st in ipairs(fin) do
                        if M.outranks(st.rank, b.rank) then b = st end
                    end
                    return b
                end
                -- a second phase only adds to a death, a game over, a green's death and the HP
                -- lost, so a plan's first-phase rank bounds its second on every rank key but
                -- `value`, which a win the second phase reads (lookWin) can raise. While a plan
                -- never asked the second outranks the best one so read, it is asked too, best
                -- first, within the same room. A plan behind only on `value` is not asked: its
                -- win would lift it past the best only where the second phase ends the chapter,
                -- and asking every plan tied ahead of `value` would spend the room on most
                -- decisions (it was never asked before this read either). A finalist the second
                -- phase drops is no reason to play it over a plan the first phase put just
                -- behind it (run tr764m: band 6's retry, turn 2,
                -- read Amelia's four finalists at 1.0 death in the second phase and played one,
                -- while two plans that moved her, at 0.25, were never asked)
                best = bestOf()
                for _, i in ipairs(idx) do
                    local st = judgedPlans[i].st
                    if not st.extended then
                        if not M.outranks(st.rank, best.rank) then break end
                        local ask = (seizesIn(st) or st.wearNext) and 0 or 1
                        if asks + ask > room then
                            look.passed = (look.passed or 0) + 1
                            break
                        end
                        asks = asks + ask
                        extend(st)
                        fin[#fin + 1] = st
                        best = bestOf()
                    end
                end
                cost.look.cpu_s = os.clock() - clock
                cost.look.extended = 1
                look.extended = true
                -- every rank's `behind` from the one best progress, as pick() sets it, and the
                -- best of the plans asked the second phase: a plan outside them is outranked by
                -- it already on the first phase (above)
                look.reply = best.replied
                for _, c in ipairs(considered) do
                    for _, st in ipairs(fin) do
                        if c.rank == st.rank then c.extended, c.lookWin = true, st.lookWin end
                    end
                end
            end
            cost.look.calls = look.calls
            if look.remembered and not look.trigger and not deep then
                cost.look.remembered_calls = look.calls
            end
        end
    end
    -- the wear's calls, time and plans past its budget, beside the lookahead's and outside its
    -- budget (FR-018's is for the irreversible transitions: spent here, the boss fight went unread)
    look.wear = wearCalls > 0 and wearCalls or nil
    look.wear_skipped = wearSkipped > 0 and wearSkipped or nil
    cost.look.wear, cost.look.wear_cpu_s, cost.look.wear_skipped = wearCalls, wearCpu, wearSkipped
    -- Whether the trainees' experience credit (M.traineeCredit) changed the rank's pick: the
    -- plans the pick chose among (the finalists after a lookahead, else every playable one)
    -- ranked again with each plan's credit taken out of its value. A plan the credit only let
    -- the beam find is not counted: the beam's search is not replayed without it; nor one the
    -- credit (a skirmish's charge on a strong kill) screened out before the judge. A floor.
    local rankPick = best
    if best and (best.trained or 0) > 0 then
        local pool = {}
        if look.extended then
            for _, st in ipairs(fin or {}) do pool[#pool + 1] = st end
        else
            for _, j in ipairs(judgedPlans) do
                if j.ok then pool[#pool + 1] = j.st end
            end
        end
        cost.steered = M.steered(best, pool) or nil
    end
    -- The playout judge (PT_PLAYOUT, #764, ADR 0512): the finalists (M.finalists: the best
    -- M.FINAL plans judged, by rank, wait-tile copies passed over, ADR 0530) are each played
    -- through the game's own enemy phase
    -- (opts.playout: harness's INSPECT.playout), cut and rewound, M.PLAYOUT_DICE times. Dice k
    -- plays the way of the plan's own rolls its stratum falls in (M.wayAt: the ways the judge
    -- split, by their chances) with the enemy phase's seed k, the same seeds for every finalist,
    -- so the finalists meet the same dice. The pick goes by the game overs met, then the
    -- protected units' deaths (a death to the plan's own counter is the way's), then the rank. A
    -- playout that fails (wedged, timed out, raised) leaves the rank's pick, and says why.
    if best and opts and opts.playout then
        local idx = {}
        for i, j in ipairs(judgedPlans) do
            if j.ok then idx[#idx + 1] = i end
        end
        table.sort(idx, function(x, y)
            return M.outranks(judgedPlans[x].st.rank, judgedPlans[y].st.rank)
        end)
        local clock, rows, failed = os.clock(), {}, nil
        local ranked = {}
        for i, j in ipairs(idx) do ranked[i] = judgedPlans[j].st end
        local finals, rest = M.finalists(ranked, M.FINAL, M.calmOf(sight, ctx, fog), best)
        local nFinal = #finals
        if opts.playoutAll then   -- the plans past the finalists follow them, in rank order
            for _, st in ipairs(rest) do finals[#finals + 1] = st end
        end
        for i = 1, #finals do
            local st = finals[i]
            local row = M.playoutRow(st, gameOver, function(plan, k, ids)
                if seizesIn(st) then return { dead = {} } end
                return opts.playout(plan, M.playoutSeed(opts.playoutSeed or 0, k), ids)
            end)
            rows[#rows + 1] = row
            if i <= nFinal then   -- a wide plan's failure leaves the finalists' pick alone
                failed = failed or row.failed
                if failed then break end
            end
        end
        -- PT_PLAYOUT=all: the plans past the finalists are kept apart, played but never picked
        local wide = {}
        while #rows > nFinal do table.insert(wide, 1, table.remove(rows)) end
        -- the rank's own pick first, so a tie keeps it (it may stand outside the plain rank order:
        -- the stall and idle rules pick too)
        for i, r in ipairs(rows) do
            if r.st == best and i > 1 then table.insert(rows, 1, table.remove(rows, i)) end
        end
        local pick = not failed and M.playoutPick(rows) or nil
        local changed = pick and pick.st ~= best
        if pick then best = pick.st end
        -- the playout played another plan: the credit's pick is not the one played
        if best ~= rankPick then cost.steered = nil end
        cost.playout = { plans = #rows + #wide, failed = failed, changed = changed or nil,
                         cpu_s = os.clock() - clock }
        best.playout = { failed = failed, changed = changed or nil, rows = {} }
        for _, r in ipairs(rows) do
            best.playout.rows[#best.playout.rows + 1] = { key = planKey(r.st), over = r.over,
                deaths = r.deaths, dice = r.dice, failed = r.failed, played = r.st == best or nil }
        end
        for _, r in ipairs(wide) do
            best.playout.rows[#best.playout.rows + 1] = { key = planKey(r.st), over = r.over,
                deaths = r.deaths, dice = r.dice, failed = r.failed, wide = true }
        end
    end
    if not best or #best.acts == 0 then return nil, nil, cost end
    best.lookahead = look
    -- best first; after a lookahead the finalists before the rest, whose ranks were never asked
    -- the second phase (the played plan heads the list either way)
    table.sort(considered, function(x, y)
        if look.extended and (x.extended == true) ~= (y.extended == true) then
            return x.extended == true
        end
        return M.outranks(x.rank, y.rank)
    end)
    best.considered = considered
    -- why each plan judged was not played (FR-020), for the failure audit: the played one
    -- nothing; else a stalled board's plan that changes nothing, one over the cap, or one the
    -- rank put below the played one. A plan the beam or a menu cut was never complete, so it
    -- is in no list: the audit finds it missing from `considered` while its acts are offered
    for _, c in ipairs(considered) do
        if c.rank == best.rank then
            c.played = true
        elseif not playable[c] then
            c.rejected = "stalled"
        else
            c.rejected = c.rank.admitted and "outranked"
                or c.rank.idle == 1 and "idle" or "over_cap"
        end
    end
    local offeredN, seen, fogged = 0, 0, 0
    for _, c in ipairs(cands) do offeredN = offeredN + #c.acts end
    for _, u in ipairs(board.units) do
        if u.faction == "red" and u.onField and not u.dead then
            if u.fogged then fogged = fogged + 1 else seen = seen + 1 end
        end
    end
    -- mend_rounds (#510 PR A): whether a plan the planner judged before the mend's later rounds
    -- (st.newer) was under the cap, beside whether the played one is
    local oldUnder = false
    for _, j in ipairs(judgedPlans) do
        if j.ok and not j.st.newer and j.st.rank.admitted then oldUnder = true end
    end
    best.audit = { offered_n = offeredN, visibility = { seen = seen, fogged = fogged },
                   budget = { exhausted = look.skipped == true, averaged = best.averaged or 0 },
                   mend_rounds = { before = oldUnder, now = best.rank.admitted == true } }
    -- no plan under the cap: the least likely to end the game, then the least over it, is
    -- played, and says so (FR-011, ADR 0384 amended)
    -- (a plan inadmissible only for being idle, a hold the game-over plans lost to, is no sacrifice)
    best.fallback = (not best.rank.admitted and best.rank.max_exceed > 0)
        and "FALLBACK_SACRIFICE" or nil
    -- the stage that admitted the played plan: 1 the wear-inclusive read, 2 the next phase's
    -- alone, 3 the next phase's with the fog read taken out (ADR 0529), 0 none (ADR 0517)
    best.rank.admit_stage = best.rank.admitted and stage or 0
    -- the stage the decision stood at: a plan the playout judge picks over the cap while stage 1
    -- holds was refused on the wear read, not the next phase's (botrun's fallback anomaly)
    best.rank.stage = stage
    -- the rule's record: each Visit or Chest offered, and whether the plan played it credited
    -- (its standing chance 0 and the judged phase's 0 too)
    for _, o in ipairs(offered) do
        for _, a in ipairs(best.acts) do
            if a.unitId == o.id and a.act == o.kind and a.move.x == o.x and a.move.y == o.y then
                o.played = true
                for _, p in ipairs(best.predict) do
                    if p.id == o.id then o.judgedDie = p.die end
                end
            end
        end
    end
    best.explore = offered
    -- the recruit, village or chest each unit was sent to (Bot.candidates' exploring), by unit id;
    -- a helper's names the goal it helps (Bot.sendHelpers, #849)
    best.goals = {}
    for id, t in pairs(ctx.exploreGoal or {}) do
        best.goals[#best.goals + 1] = { id = id, x = t.x, y = t.y, stage = t.stage, helps = t.helps }
    end
    table.sort(best.goals, function(a, b) return a.id < b.id end)
    -- each door memory says brings reds (Bot's releasesOf, #766): how many strikers its front
    -- needs, how many stand ready, whether a recruit it took has a talker ready, and whether a
    -- plan that opens it forfeits its stake; a thief the calendar brings is one too (`arrival`,
    -- its board turn, and `due`, whether its stage job is on: ADR 0483)
    best.releases = {}
    for _, r in ipairs(ctx.releases or {}) do
        -- who the release reads as its strikers and talkers (id, gap, and a talker's door
        -- flag): `staged` and `talkReady` default true on empty lists, so the trace says which
        -- held (#766, R7's Ch14 door read staged from turn 1 with none ready)
        local strikers, talkers = {}, {}
        for _, x in ipairs(r.strikers or {}) do strikers[#strikers + 1] = { id = x.u.id, gap = x.gap } end
        for _, x in ipairs(r.talkers or {}) do
            talkers[#talkers + 1] = { id = x.u.id, charId = x.charId, gap = x.gap, atDoor = x.atDoor }
        end
        best.releases[#best.releases + 1] = { key = r.key, x = r.x, y = r.y, need = r.need, ready = r.ready,
                                              talkReady = r.talkReady, staged = r.staged,
                                              arrival = r.arrival, due = r.due,
                                              strikers = strikers, talkers = talkers }
    end
    -- every job the strategy layer priced this decision (bot.lua notePrice), and which unit's
    -- chain took it (`chosen`: its place in the chain, ctx.jobs)
    local chosen = {}
    for uid, c in pairs(ctx.jobs or {}) do
        for i, j in ipairs(c) do chosen[Bot.jobKey(uid, j.t.id, j.t.x, j.t.y)] = i end
    end
    best.jobs = {}
    for _, p in pairs(ctx.jobPrices or {}) do
        local row = copy(p)
        row.chosen = chosen[Bot.jobKey(p.id, p.goal, p.x, p.y)]
        best.jobs[#best.jobs + 1] = row
    end
    table.sort(best.jobs, function(a, b)
        if a.id ~= b.id then return a.id < b.id end
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    -- the enemies the plan was made against: in sight, and those a retry remembers (ctx.threats,
    -- ADR 0399), so a death by a remembered one is never graded `fog` (botrun.grade)
    best.enemies = {}
    for _, e in ipairs(ctx.threats) do best.enemies[e.id] = true end
    -- and the reds its own doors and walls bring out from under a roof (leftBy): the judged
    -- phase played them (sight.unroof), so their coming is the plan's, never a surprise
    -- (M.surprise; ADR 0543: vanilla Ch14's (22,17) door brings Rennac and four Fighters, and
    -- the plan that struck three and talked him over was dropped as soon as its door opened)
    -- by the index of the act that opens the door (expect[i].opened), so M.surprise expects each
    -- only from that act on. Only where the sight reads the change (sight.mapChange gives the
    -- terrain each tile takes): the door's own tile alone says what the tile BECOMES nowhere, so
    -- without the read (test fakes) nothing is known to come out and `brings` is empty.
    best.brings = {}
    for i, x in ipairs(best.expect) do
        if x.opened then
            local _, terrainAfter = changeOf({ [x.opened] = true })
            for _, u in ipairs(next(terrainAfter) and board.units or {}) do
                local _, out = leftBy(u, terrainAfter)
                if out and u.faction == "red" and not best.brings[u.id] then best.brings[u.id] = i end
            end
        end
    end
    -- the status staves its judged phase casts on units (st.casts), as a list for the trace:
    -- what the status trigger read (M.statusLands, ADR 0544)
    best.castList = {}
    for _, id in ipairs(sortedKeys(best.casts or {})) do
        local c = best.casts[id]
        best.castList[#best.castList + 1] = { target = id, status = c.status, p = c.p }
    end
    best.talks = {}
    for c in pairs(talks) do best.talks[#best.talks + 1] = c end
    table.sort(best.talks)
    best.seizable = seizable
    best.gentle = gentle
    -- whether the plan takes the Seize offered, whether any plan judged took it, and whether
    -- one did within the cap: a skip is a fault only when a legal Seize under the cap was there
    -- to take (FR-015, botrun's seize skips)
    best.seizes, best.seizeJudged, best.seizeAdmitted = seizesIn(best), false, false
    best.tried = ctx.tried   -- the units each stalled goal was given to (Bot.candidates' opts.tried)
    best.stuck = ctx.stuck   -- the goals units are blocked from (Bot.candidates' opts.stuck)
    for _, c in ipairs(considered) do
        if c.seizes then
            best.seizeJudged = true
            best.seizeAdmitted = best.seizeAdmitted or c.rank.admitted
        end
    end
    -- the ledger as this plan leaves it: what it forfeits is closed
    local shut = {}
    for _, id in ipairs(best.forfeited) do shut[id] = true end
    best.nearest = nearest   -- the near half of botrun's progress record
    best.march = ctx.marchFlat
        and M.marchRecord(assigned, ctx, judgedPlans, best, turnsTo, progress) or nil
    best.ledger = {}
    for _, r in ipairs(ledger) do
        best.ledger[#best.ledger + 1] = { id = r.id, kind = r.kind, closes_on = r.closes_on,
                                          needs = r.needs,
                                          status = shut[r.id] and "closed" or r.status }
    end
    -- Sturdy first, fragile last (#510 PR A's fog rule): the acts of units the fog's strike
    -- threatens (predict's `fog`) are played after the others', the most threatened last, so a
    -- unit that shows what the fog hid moves before them and botrun's replan (M.surprise: a
    -- newly seen enemy) plans them around it. Kept only when the plan rebuilt in that order
    -- expects every act to end as judged (extend's expect: HP, a kill, the target's HP).
    local fogBy, any = best.fogBy or {}, false
    for _, p in ipairs(best.predict or {}) do
        if fogBy[p.id] then p.fog, any = fogBy[p.id], true end
    end
    if any then
        local order = {}
        for i, a in ipairs(best.acts) do order[i] = { a = a, i = i, f = fogBy[a.unitId] or 0 } end
        table.sort(order, function(x, y)
            if x.f ~= y.f then return x.f < y.f end
            return x.i < y.i
        end)
        local st = start
        for _, o in ipairs(order) do
            st = st and extend(st, o.a, o.a.unitId, true)
        end
        local was, same = {}, st ~= nil
        for i, a in ipairs(best.acts) do was[key(a)] = best.expect[i] end
        for i, a in ipairs(st and st.acts or {}) do
            local x, y = was[key(a)], st.expect[i]
            if not x or x.hp ~= y.hp or x.gone ~= y.gone or x.targetHp ~= y.targetHp then
                same = false
            end
        end
        if same then
            best.acts, best.expect = st.acts, st.expect
            -- the key list in place: the considered record's `acts` is this same table, and a
            -- replay reads the plan in the order it is played
            local keys = keysOf(best)
            for i = 1, #keys do best.keys[i] = keys[i] end
            -- and the rank's key: every comparison is done, so it only names the plan again
            best.rank.key = table.concat(best.keys, " ")
        end
    end
    return best.acts[1], best, cost
end

-- Why the board `after` the plan's k-th act (played from `before`) is off what the plan
-- expected, so the rest of it was planned for a board that is not there; nil when act k + 1
-- may be played as planned. An enemy the game hides in fog (`fogged`, US_BIT9) is not in sight;
-- `legal(act, unit)` is sight.legal, the game's own word on whether the next act is offered.
-- Taking LESS from a counter, or dealing more without a kill, is no surprise: the plan
-- reckoned with worse.
function M.surprise(plan, k, before, after, legal)
    local a, x, nxt = plan.acts[k], plan.expect[k], plan.acts[k + 1]
    if not (a and x and nxt) then return "the plan is played out" end
    local now = {}
    for _, u in ipairs(after.units) do
        if u.onField and not u.dead then now[u.id] = u end
    end
    for _, u in ipairs(before.units) do
        if u.faction == "blue" and u.onField and not u.dead and not now[u.id] then
            return "a unit of ours fell"
        end
    end
    local actor = now[a.unitId]
    local at = endTile(a)
    if actor and (actor.x ~= at.x or actor.y ~= at.y) then return "the move ended short" end
    if actor and x.hp and actor.hp < x.hp then return "the counter took more than expected" end
    -- the enemy side: the plan's enemies, less every kill and Talk it expected by now
    local gone = {}
    for i = 1, k do
        if plan.expect[i].gone then gone[plan.expect[i].gone] = true end
    end
    -- a red the plan's own door brings out (plan.brings: the index of the act that opens it) is
    -- one of the plan's enemies from that act on, and a surprise before it
    local expected = {}
    for id in pairs(plan.enemies) do expected[id] = true end
    for id, at in pairs(plan.brings or {}) do
        if at <= k then expected[id] = true end
    end
    for _, u in pairs(now) do
        if u.faction == "red" and not expected[u.id] and not u.fogged then
            return "an enemy came into sight"
        end
    end
    for id in pairs(expected) do
        local e = now[id]
        local alive = e ~= nil and e.faction == "red"
        if gone[id] and alive then return "the kill missed" end
        if not gone[id] and not alive then return "an unexpected kill" end
    end
    local t = a.act == "attack" and now[a.targetId]
    if t and x.targetHp and t.hp > x.targetHp + 0.5 then return "a blow missed" end
    local h = x.heals and now[x.heals.id]
    if h and h.hp < x.heals.hp then return "the heal fell short" end
    -- the next act must still be there to play, and the game must still offer it: a kept act
    -- is played on the game's word, never the plan's (a wall an earlier blow broke, a door
    -- already opened, a heal whose counter missed: each crashed a run when it was not asked)
    local u = now[nxt.unitId]
    if not u or not Board.canAct(u) then return "the next unit cannot act" end
    return legal and legal(nxt, u) or nil
end

return M
