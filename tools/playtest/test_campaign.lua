-- Tests for campaign.lua -- the bot playing chapter to chapter (#510 step 9 PR E), over a fake
-- game: a list of chapters, each with a scripted list of attempt outcomes, so no emulator.
-- Run: lua tools/playtest/test_campaign.lua
local here = (arg[0]:match("(.*/)")) or "./"
local Campaign = dofile(here .. "campaign.lua")
local Json = dofile(here .. "json.lua")
local Bot = dofile(here .. "bot.lua")

local tests, fails = 0, 0
local function check(got, want, msg)
    tests = tests + 1
    if got ~= want then
        fails = fails + 1
        print(string.format("FAIL: %s\n  got  %s\n  want %s", msg, tostring(got), tostring(want)))
    end
end

-- A deterministic random(): cycles through `seq`.
local function cycle(seq)
    local i = 0
    return function()
        i = i % #seq + 1
        return seq[i]
    end
end

local function roster()
    return {
        { id = 1, charId = 0x01, classId = 2, level = 5, forced = true, canUse = {}, items = {} },
        { id = 2, charId = 0x02, classId = 5, level = 3, canUse = { [0x10] = true }, items = {} },
        { id = 3, charId = 0x03, classId = 0x26, level = 9, canUse = {}, items = {} },
        { id = 4, charId = 0x04, classId = 5, level = 1, canUse = {}, items = {} },
    }
end

-- A fake game. o.chapters = { { id, outcomes = { "won"|"lost"|"dead"|"stuck"|"crashed"|"timeout"... },
-- options = n (a route split before it), needs = Bot.team's demands/answers/strength } };
-- "dead" is a win with a death, "spoiled" a win with a recruit missed. o.route = the
-- campaign's route setting, o.game the game (default "fake"). Each attempt's record carries a
-- timeline tagged with its attempt number (`tag`).
-- o.sealAt = the campaign's promotion level (#639; unset plays 10, so a unit holding a seal
-- is level 10 or more, as the game's own check needs).
local function fakeGame(o)
    local g = { at = 0, saved = {}, loads = 0, deployed = {}, bought = {}, used = {}, calls = {},
                plays = {}, emitted = {}, seeds = {}, routeAsked = nil, attempt = 0, dice = {},
                kept = 0, restored = {} }
    g.api = {
        Bot = Bot, Json = Json,
        info = { game = o.game or "fake", rom_hash = "abc", mode = "normal", seed = 7, campaign = "c1",
                 route = o.route, sealAt = o.sealAt },
        random = o.random or cycle({ 0.1, 0.6, 0.3, 0.9, 0.5 }),
        arrive = function(route)
            g.at = g.at + 1
            local ch = o.chapters[g.at]
            if not ch then return "end" end
            if ch.options then g.routeAsked = route({ "a", "b" }) end
            if ch.arriveFails then return nil, "the world map never handed over" end
            g.attempt = 0
            return { chapter = ch.id, carried = ch.carried, carriedUnknown = ch.carriedUnknown,
                     bots = ch.bots, chests = ch.chests }
        end,
        seed = function(ch) g.seeds[#g.seeds + 1] = ch; if o.seed then o.seed(ch) end end,
        snapshot = function()
            return o.snapshot or { gold = o.gold or 0, party = {}, convoy = {}, shops = {} }
        end,
        save = function(ch, record)
            g.saved[#g.saved + 1] = ch
            g.carriedSaved = g.carriedSaved or {}
            g.carriedSaved[ch] = record.carried
            g.records = g.records or {}
            g.records[ch] = record
            return true
        end,
        load = function() g.loads = g.loads + 1; return true end,
        -- a won attempt's end state, named chapter/attempt; restore records the name
        keep = function()
            g.kept = g.kept + 1
            return o.chapters[g.at].id .. "/" .. g.attempt
        end,
        restore = function(st)
            g.restored[#g.restored + 1] = st
            if o.restoreFails then return nil, "the restored state reads turn 12" end
            return true
        end,
        roster = roster,
        cap = function() return o.cap end,
        healStaves = function()
            g.healStavesAsked = (g.healStavesAsked or 0) + 1
            return { [0x4B] = true, [0x4C] = true, [0x4D] = true, [0x4E] = true }
        end,
        teamGroups = function()
            return { ["2"] = "lord", ["5"] = "mounted", ["38"] = "healer" }, { mounted = 3 }
        end,
        needs = function(_, arms, gives)
            g.needsAsked = (g.needsAsked or 0) + 1
            g.arms, g.gives = arms, gives
            return o.chapters[g.at].needs or { demands = {}, answers = {}, strength = {} }
        end,
        -- Formation (#849): an `arrange` is run on o.view (the harness's Formation view) and
        -- its placements handed back, as harness.lua's api.deploy does
        deploy = function(ids, arrange)
            g.deployed[#g.deployed + 1] = ids
            g.arranged = g.arranged or {}
            g.arranged[#g.arranged + 1] = arrange and arrange(o.view) or false
            return true, arrange and g.arranged[#g.arranged] or nil
        end,
        sight = function() return o.sight end,
        gold = function() return o.gold or 0 end,
        stock = function() return o.stock or {} end,
        buy = function(p)
            g.bought[#g.bought + 1] = p
            o.gold = (o.gold or 0) - (p.price or 0)   -- the purse pays, as the game does
            g.calls[#g.calls + 1] = "buy"
            return true
        end,
        -- a sale: the purse rises by the item's sell price, as the shop screen's does
        sell = function(a)
            g.sold = g.sold or {}
            g.sold[#g.sold + 1] = a
            g.calls[#g.calls + 1] = "sell"
            o.gold = (o.gold or 0) + a.price
            return true
        end,
        -- nil: the game gives no convoy (HasConvoyAccess); o.convoy = its items
        convoy = function() return o.convoy end,
        give = function(a) g.calls[#g.calls + 1] = "give"; return true end,
        take = function(a) g.calls[#g.calls + 1] = "take"; return true end,
        use = function(a, pick)
            g.used[#g.used + 1] = a.unit
            g.calls[#g.calls + 1] = "use"
            g.picks = g.picks or {}
            g.picks[#g.picks + 1] = pick
            -- a seal answers with its promotion record, as harness.lua's api.use does
            if a.seal then
                return true, { charId = a.unit, level = 10, from_class = 0x0C, options = { 0x35, 0x34 },
                               chosen = 0x34, rule_reason = "caps" }
            end
            return true
        end,
        claims = function() return o.claims or {} end,
        -- harness.lua's advanceDice: the draws advanced, handed back for the record
        advanceDice = function(n) g.dice[#g.dice + 1] = n; return n end,
        play = function(style, claims, attempt, pick, dice)
            local ch = o.chapters[g.at]
            g.attempt = g.attempt + 1
            local out = (ch.outcomes or {})[g.attempt] or "won"
            g.plays[#g.plays + 1] = { chapter = ch.id, style = style, claims = claims,
                                      attempt = attempt, pick = pick, dice = dice }
            local deaths = {}
            if out == "dead" or out == "lost" then
                deaths = { { id = 2, charId = 0x02, faction = "blue", turn = 3, killer = 0x40,
                             killerId = 0x90, killerClass = 0x0C, phase = "enemy" } }
            end
            local won = out == "won" or out == "dead" or out == "spoiled"
            return { outcome = won and "won" or out, clean = out == "won", turns = 4,
                     deaths = deaths, trace = "t" .. g.attempt,
                     -- botrun's timeline of the attempt, tagged by its number
                     timeline = { tag = g.attempt, units = {}, deaths = {}, closings = {},
                                  items = {}, setup = o.setup and o.setup(g.attempt) or {},
                                  jobs = o.jobs },
                     clear = { won = won, lost = deaths,
                               recruits_missing = out == "spoiled" and { 0x30 } or {},
                               rewards_missing = {} } }
        end,
        emit = function(line) g.emitted[#g.emitted + 1] = line end,
        log = function() end,
    }
    return g
end

local function lines(g)
    local out = {}
    for _, l in ipairs(g.emitted) do
        out[#out + 1] = Json.decode(l:sub(#Campaign.PREFIX + 1))
    end
    return out
end

local function test_restart_redraws_style_not_seed()
    local g = fakeGame({ chapters = { { id = 3, outcomes = { "lost", "dead", "won" } } } })
    local ok = Campaign.run(g.api)
    check(ok, true, "the campaign ends done")
    check(#g.plays, 3, "three attempts")
    check(g.loads, 2, "each failed attempt loads the chapter-start state back")
    for _, p in ipairs(g.plays) do
        check(g.api.info.seed, 7, "the seed is never redrawn")
        check(p.chapter, 3, "every attempt is the same chapter")
    end
    local same = Json.encode(g.plays[1].style) == Json.encode(g.plays[2].style)
        and Json.encode(g.plays[2].style) == Json.encode(g.plays[3].style)
    check(same, false, "a restart draws a new style")
end
test_restart_redraws_style_not_seed()

-- api.startOnly = n (montecarlo.py `starts`, T100e): the campaign stops once chapter n's start
-- state is saved, never playing it, since a cell only loads that start.
local function test_a_starts_campaign_stops_at_its_last_start()
    local g = fakeGame({ chapters = { { id = 1, outcomes = { "won" } },
                                      { id = 2, outcomes = { "won" } } } })
    g.api.startOnly = 2
    local ok, why = Campaign.run(g.api)
    check(ok, true, "stopping at the last start is a finished run")
    check(#g.saved, 2, "both starts are saved")
    check(#g.plays, 1, "the last chapter is never played")
    check(why, "chapter 2's start is saved", "and it says where it stopped")
end
test_a_starts_campaign_stops_at_its_last_start()

-- api.only = k plays the style the loop plays at attempt k after k - 1 failures, and only
-- it: no state saved, no chapter after it, and a k past the styles there are says so.
local function test_one_attempt_alone_is_the_loops_kth()
    local seq = fakeGame({ chapters = { { id = 3, outcomes = { "lost", "dead", "won" } } } })
    Campaign.run(seq.api)
    local alone = fakeGame({ chapters = { { id = 3 }, { id = 4 } } })
    alone.api.only = 3
    local ok, why = Campaign.run(alone.api)
    check(ok, true, "one attempt played is a finished run")
    check(#alone.plays, 1, "only the one attempt is played")
    -- the loop's attempt 3 also carries its memory (ADR 0399); the style drawn is the same
    local drawn = {}
    for k, v in pairs(seq.plays[3].style) do
        if k ~= "memory" then drawn[k] = v end
    end
    check(Json.encode(alone.plays[1].style), Json.encode(drawn),
          "attempt 3 alone plays the loop's third style")
    check(alone.plays[1].attempt, 3, "and is numbered 3")
    check(#alone.saved, 0, "it writes no chapter-start state")
    check(why, "chapter 3 attempt 3: won", "and stops after it")
    local none = fakeGame({ chapters = { { id = 3 } } })
    none.api.only = 99
    local nok, nwhy = Campaign.run(none.api)
    check(nok, true, "a k past every style is an answer, not a crash")
    check(#none.plays, 0, "nothing is played")
    check(nwhy:match("has %d+ styles, not 99") ~= nil, true, "it says how many there are")
end
test_one_attempt_alone_is_the_loops_kth()

-- A diagnostic replay of attempt k (botrun.lua's api.diag, #510 step 9 PR F): its DIAG line is
-- all it writes. botrun hands no record back, and the campaign writes no CAMPAIGN line, so no
-- endpoint is recorded.
local function test_a_diagnostic_attempt_writes_no_campaign_line()
    local g = fakeGame({ chapters = { { id = 3 }, { id = 4 } } })
    g.api.only, g.api.diag = 1, { ref = 1, mode = "deep" }
    local play = g.api.play
    g.api.play = function(...) play(...); return nil end
    local ok, why = Campaign.run(g.api)
    check(ok, true, "a diagnostic attempt played is a finished run")
    check(#g.plays, 1, "the one attempt is played")
    check(#lines(g), 0, "no CAMPAIGN line is written")
    check(why, "chapter 3 attempt 1: diagnostic replayed", "and it says what it did")
end
test_a_diagnostic_attempt_writes_no_campaign_line()

local function test_attempts_recorded()
    local g = fakeGame({ chapters = { { id = 3, outcomes = { "lost", "stuck", "won" } },
                                      { id = 4, outcomes = { "won" } } } })
    Campaign.run(g.api)
    local ls = lines(g)
    check(#ls, 3, "one line per chapter and one for the campaign")
    check(ls[1].chapter, 3, "the first chapter's line")
    check(ls[1].attempts, 3, "attempts counted")
    check(ls[1].outcome, "cleared", "cleared on the third")
    check(#ls[1].failures, 2, "both failed attempts recorded")
    check(ls[1].failures[1].outcome, "lost", "the first failure's outcome")
    check(ls[1].failures[1].deaths[1].charId, 0x02, "with its deaths")
    check(ls[1].failures[2].outcome, "stuck", "a stuck run is a failed attempt, restarted")
    check(type(ls[1].failures[1].style.aggression), "string", "with its style")
    check(ls[2].attempts, 1, "the next chapter cleared on its first")
    check(ls[3].outcome, "done", "the campaign line")
    check(ls[3].chapters, 2, "names how many chapters it played")
    check(ls[3].campaign, "c1", "every line names the campaign")
end
test_attempts_recorded()

local function test_state_written_per_chapter_start()
    local g = fakeGame({ chapters = { { id = 1 }, { id = 2, outcomes = { "lost" } }, { id = 3 } } })
    Campaign.run(g.api)
    check(table.concat(g.saved, ","), "1,2,3", "one state per chapter start, never per attempt")
end
test_state_written_per_chapter_start()

local function test_route_is_the_campaign_setting()
    local g = fakeGame({ route = 2, chapters = { { id = 1 }, { id = 2, options = 2 } } })
    Campaign.run(g.api)
    check(g.routeAsked, 2, "the split takes the campaign's route setting")
    for _, p in ipairs(g.plays) do check(p.style.route, 2, "every attempt's style carries it") end
    g = fakeGame({ chapters = { { id = 1 }, { id = 2, options = 2 } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a split with no route set stops the campaign: the route is never drawn")
    check(why:find("route") ~= nil, true, "naming the route")
end
test_route_is_the_campaign_setting()

-- #639: the campaign's sealAt reaches every attempt's style (the record says which policy it
-- played) and Bot.uses: unit 3 (level 10) holds a seal the fake game says promotes it, so it is
-- used with no setting and kept at 20.
local function test_seal_at_is_the_campaign_setting()
    local function run(sealAt)
        local g = fakeGame({ cap = 2, sealAt = sealAt, random = cycle({ 0.1 }),
                             chapters = { { id = 1, needs = { demands = { { id = "s", kind = "sustain", need = 1 } },
                                                              answers = { [0x03] = { s = true } }, strength = {} } } } })
        local base = g.api.roster
        g.api.roster = function()
            local r = base()
            r[3].level = 10
            r[3].items = { { id = 0x88, kind = "other", uses = 1, promotes = true } }
            return r
        end
        Campaign.run(g.api)
        return g
    end
    local g = run(nil)
    check(table.concat(g.used, ","), "3", "no sealAt: the seal is used")
    check(g.plays[1].style.sealAt, 10, "and the style says 10, never nothing (a record names its policy)")
    g = run(20)
    check(table.concat(g.used, ","), "", "sealAt 20: a L10 unit's seal is kept")
    for _, p in ipairs(g.plays) do check(p.style.sealAt, 20, "every attempt's style carries sealAt") end
end
test_seal_at_is_the_campaign_setting()

-- ADR 0539: a retry after a healer's staff ran dry seats a second healer. The first attempt
-- stalls with unit 3's Mend (0x4C) spent to nothing (its bags are bare ids, as BotRun.snapshot
-- records them); the retry fields unit 4, the other healer, where the first fielded unit 2 (the
-- fill's first joiner).
local function test_a_retry_after_a_staff_ran_dry_seats_a_second_healer()
    local g = fakeGame({ cap = 3,
                         setup = function(n)
                             if n ~= 1 then return {} end
                             return { units = { { charId = 0x03, items = { 0x4C } } },
                                      closing = { { charId = 0x03, items = { 0x6C } } } }
                         end,
                         chapters = { { id = 1, outcomes = { "stuck", "won" },
                                        needs = { demands = { { id = "s", kind = "sustain", need = 1 } },
                                                  answers = { [0x03] = { s = true }, [0x04] = { s = true } },
                                                  strength = {} } } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[4].classId = 0x26
        return r
    end
    Campaign.run(g.api)
    check(#g.deployed, 2, "two attempts, each fielded")
    check(table.concat(g.deployed[1], ","), "1,3,2", "the first: one healer, then the fill")
    check(table.concat(g.deployed[2], ","), "1,3,4", "the retry: the second healer before the fill")
    check((g.healStavesAsked or 0) > 0, true, "the heal staves are the game's (api.healStaves)")
end
test_a_retry_after_a_staff_ran_dry_seats_a_second_healer()

-- The promotions a prep made are on the chapter line's prep entry (montecarlo.py files them on the
-- attempt's BOTRUN record as `promotions`), and the use is handed the branch rule.
local function test_promotions_are_recorded()
    local g = fakeGame({ cap = 2, random = cycle({ 0.1 }),
                         chapters = { { id = 1, needs = { demands = { { id = "s", kind = "sustain", need = 1 } },
                                                          answers = { [0x03] = { s = true } }, strength = {} } } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[3].level = 10
        r[3].items = { { id = 0x88, kind = "other", uses = 1, promotes = true } }
        return r
    end
    Campaign.run(g.api)
    local prep = (lines(g)[1].prep or {})[1] or {}
    local p = (prep.promotions or {})[1] or {}
    check(p.charId, 3, "the promotion names the unit")
    check(p.chosen, 0x34, "and the class taken")
    check(p.item, 0x88, "and the seal")
    check(#(p.options or {}), 2, "and the classes the menu offered")
    check(p.rule_reason, "caps", "and the rule's reason")
    check(g.picks and g.picks[1], Bot.pickBranch, "the use was handed Bot.pickBranch")
end
test_promotions_are_recorded()

local function test_crash_is_never_retried()
    local g = fakeGame({ chapters = { { id = 1, outcomes = { "crashed", "won" } }, { id = 2 } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a crash stops the campaign")
    check(#g.plays, 1, "and is not retried")
    check(g.loads, 0, "no restart")
    check(why:find("crashed") ~= nil, true, "the reason says so")
    local ls = lines(g)
    check(ls[#ls].outcome, "crashed", "the campaign line says crashed")
end
test_crash_is_never_retried()

-- A decision over its frame budget (botrun's `timeout`, ADR 0411) stops the campaign as a crash
-- does, under its own name: a retry would meet the same board and spend the same budget.
local function test_timeout_is_never_retried()
    local g = fakeGame({ chapters = { { id = 1, outcomes = { "timeout", "won" } }, { id = 2 } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a timeout stops the campaign")
    check(#g.plays, 1, "and is not retried")
    check(g.loads, 0, "no restart")
    local ls = lines(g)
    check(ls[#ls].outcome, "timeout", "the campaign line says timeout")
    check(ls[#ls - 1].outcome, "timeout", "and so does the chapter's")
    check(why:find("attempt 1") ~= nil, true, "the reason names the attempt")
end
test_timeout_is_never_retried()

local function test_arrive_failure_is_a_crash()
    local g = fakeGame({ chapters = { { id = 1, arriveFails = true } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a world map the harness cannot ride stops the campaign")
    check(why:find("never handed over") ~= nil, true, "with the harness's reason")
end
test_arrive_failure_is_a_crash()

local function test_infeasible_after_max_attempts()
    local saved = Campaign.MAX_ATTEMPTS
    Campaign.MAX_ATTEMPTS = 4
    -- One claim: 3 aggressions x 2 = 6 styles, so the allowance (4) is what stops it.
    local g = fakeGame({ claims = { { id = "a", kind = "carry", unit = { 1 }, vs = "all" } },
                         chapters = { { id = 5, outcomes = { "lost", "lost", "lost", "lost",
                                                              "won" } }, { id = 6 } } })
    local ok, why = Campaign.run(g.api)
    Campaign.MAX_ATTEMPTS = saved
    check(ok, false, "no clean clear in the allowance stops the campaign")
    check(#g.plays, 4, "exactly the allowance is spent")
    check(why:find("chapter 5") ~= nil, true, "naming the chapter")
    local ls = lines(g)
    check(ls[1].outcome, "infeasible", "the chapter line says infeasible")
    check(#ls[1].failures, 4, "every attempt's failure is kept")
    check(ls[2].outcome, "infeasible", "and so does the campaign line")
end
test_infeasible_after_max_attempts()

-- the scout lap (api.scout, ADR 0409 as #664 amends it): a chapter keeps every attempt for a
-- clean clear; a win that is not clean is kept (api.keep) and carried on from only at the cap.
-- Today's rule (the first win with no unit lost) would have carried on from attempt 1 here
local function test_the_scout_lap_tries_every_attempt_for_a_clean_clear()
    local g = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "spoiled", "dead", "won" } }, { id = 6 } } })
    g.api.scout = true
    check(Campaign.run(g.api), true, "scout: the lap reaches the game's end")
    local ls = lines(g)
    check(ls[1].outcome .. " " .. ls[1].attempts, "cleared 3",
          "scout: a later clean clear is played for, not passed up for an unclean win")
    check(#g.restored, 0, "scout: a clean clear carries on from itself, no kept win restored")
    for _, l in ipairs(ls) do check(l.scout, true, "scout: every line says scout") end
end
test_the_scout_lap_tries_every_attempt_for_a_clean_clear()

-- at the cap the lap carries on from the best win: the fewest player units lost, then the
-- earliest; its state is restored, the line says which attempt, and the dead are not carried
local function test_the_scout_lap_carries_on_from_the_best_win_at_the_cap()
    local g = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "dead", "lost", "spoiled", "spoiled", "lost" } },
        { id = 6, outcomes = { "lost", "dead", "lost", "dead", "lost" } }, { id = 7 } } })
    g.api.scout, g.api.attempts = true, 5
    check(Campaign.run(g.api), true, "scout, cap 5: the lap goes on")
    local ls = lines(g)
    check(ls[1].outcome .. " " .. ls[1].attempts .. " " .. ls[1].scouted_from, "scouted 5 3",
          "scout: no unit lost beats a death, and the first such win is taken")
    check(ls[1].deaths and #ls[1].deaths, 0, "scout: the line keeps that win's deaths (none)")
    check(ls[1].missed.recruits[1], 0x30, "scout: and what that win missed")
    check(ls[2].outcome .. " " .. ls[2].attempts .. " " .. ls[2].scouted_from, "scouted 5 2",
          "scout: with a death in every win, the first win is taken")
    check(ls[2].deaths[1].charId, 0x02, "scout: the line keeps who died")
    check(table.concat(g.restored, ","), "5/3,6/2", "scout: each chapter's kept win is restored")
    check(g.carriedSaved[7] and table.concat(g.carriedSaved[7], ","), "1,3,4",
          "scout: the dead are not carried")
    check(ls[3].outcome, "cleared", "scout: a clean chapter is still cleared")
    -- with no win in the cap the lap still stops, and without the flag a win is never kept
    local none = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "lost", "lost" } }, { id = 6 } } })
    none.api.scout, none.api.attempts = true, 2
    check(Campaign.run(none.api), false, "scout: no win in the cap stops the lap")
    local plain = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "spoiled", "dead" } }, { id = 6 } } })
    plain.api.attempts = 2
    check(Campaign.run(plain.api), false, "no scout: no clean clear stops the campaign")
    check(lines(plain)[1].scout, nil, "no scout: no line says scout")
    check(plain.kept, 0, "no scout: no win's state is kept")
end
test_the_scout_lap_carries_on_from_the_best_win_at_the_cap()

-- of two wins that lost as many units, the one that missed fewer recruits and rewards is kept;
-- a kept state the harness cannot put back stops the lap as a crash (a harness fault)
local function test_the_scout_lap_breaks_a_tie_on_misses_and_a_failed_restore_crashes()
    local g = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "spoiled", "lost", "won" } }, { id = 6 } } })
    -- attempt 3: won, not clean (a green died), nothing missed and no player unit lost
    local play = g.api.play
    g.api.play = function(...)
        local r = play(...)
        if g.attempt == 3 then
            r.clean = false
            r.deaths = { { id = 9, charId = 0x50, faction = "green", turn = 2 } }
            r.clear = { won = true, lost = r.deaths, recruits_missing = {}, rewards_missing = {} }
        end
        return r
    end
    g.api.scout, g.api.attempts = true, 3
    check(Campaign.run(g.api), true, "scout, tie: the lap goes on")
    check(lines(g)[1].scouted_from, 3, "scout: the win that missed nothing beats the earlier one")
    local bad = fakeGame({ game = "vanilla", restoreFails = true, chapters = {
        { id = 5, outcomes = { "dead", "lost" } }, { id = 6 } } })
    bad.api.scout, bad.api.attempts = true, 2
    local ok, why = Campaign.run(bad.api)
    check(ok, false, "scout: a kept state that does not read back stops the lap")
    check(lines(bad)[1].outcome, "crashed", "scout: as a crash, the harness failing")
    check(why:find("restore: the restored state reads turn 12", 1, true) ~= nil, true,
          "scout: with the harness's reason")
end
test_the_scout_lap_breaks_a_tie_on_misses_and_a_failed_restore_crashes()

-- a count gate the ending did not pay (#764: vanilla Ch19's Light Brand, six greens alive) is a
-- miss like a recruit's: attempt 3 lost no unit but missed the gate, so it does not beat attempt
-- 1's win with one recruit missed (a tie keeps the earlier one)
local function test_the_scout_lap_counts_a_missed_count_gate()
    local g = fakeGame({ game = "vanilla", chapters = {
        { id = 5, outcomes = { "spoiled", "lost", "won" } }, { id = 6 } } })
    local play = g.api.play
    g.api.play = function(...)
        local r = play(...)
        if g.attempt == 3 then
            r.clean = false
            r.clear = { won = true, lost = {}, recruits_missing = {}, rewards_missing = {},
                        gates_missing = { { min = 6, item = 0x10, alive = 3 } } }
        end
        return r
    end
    g.api.scout, g.api.attempts = true, 3
    check(Campaign.run(g.api), true, "scout, gate: the lap goes on")
    check(lines(g)[1].scouted_from, 1, "scout: a missed count gate is a miss")
end
test_the_scout_lap_counts_a_missed_count_gate()

-- test_a_won_attempt_that_spoiled_a_part_is_retried: attempt 1 is won with a recruit missed,
-- attempt 2 is clean; the failure keeps what spoiled it and the attempt's trace.
local function test_a_won_attempt_that_spoiled_a_part_is_retried()
    local g = fakeGame({ chapters = { { id = 3, outcomes = { "spoiled", "won" } } } })
    Campaign.run(g.api)
    local ls = lines(g)
    check(ls[1].outcome, "cleared", "spoiled: cleared on the retry")
    check(ls[1].attempts, 2, "spoiled: at attempt 2")
    local f = ls[1].failures[1]
    check(f and f.clear.recruits_missing[1], 0x30, "spoiled: the failure says what was missed")
    check(f and f.trace, "t1", "spoiled: and names its trace")
end
test_a_won_attempt_that_spoiled_a_part_is_retried()

-- vanilla is beaten clean by strong players, so no clean clear there is the bot's fault
-- (#510 step 9 design, decision 2); Manchego Stars keeps "infeasible"
local function noCleanClear(game)
    local saved = Campaign.MAX_ATTEMPTS
    Campaign.MAX_ATTEMPTS = 2
    local g = fakeGame({ game = game, chapters = { { id = 5, outcomes = { "spoiled", "dead" } },
                                                   { id = 6 } } })
    local ok, why = Campaign.run(g.api)
    Campaign.MAX_ATTEMPTS = saved
    return ok, why, lines(g)
end

local function test_vanilla_without_a_clean_clear_is_a_bot_fault()
    local ok, why, ls = noCleanClear("vanilla")
    check(ok, false, "bot fault: the campaign stops")
    check(ls[1].outcome, "bot_fault", "bot fault: the chapter line")
    check(ls[2].outcome, "bot_fault", "bot fault: the campaign line")
    check(why:find("bot fault", 1, true) ~= nil, true, "bot fault: said in the why")
end
test_vanilla_without_a_clean_clear_is_a_bot_fault()

local function test_ours_without_a_clean_clear_is_infeasible()
    local _, _, ls = noCleanClear("ours")
    check(ls[1].outcome, "infeasible", "ours: infeasible")
end
test_ours_without_a_clean_clear_is_infeasible()

local function test_between_deploys_shops_promotes()
    -- priced per buyer, as the harness does (every roster unit pays the same here)
    local stock = { { item = 0x6C, price = { 300, 300, 300, 300 }, vulnerary = true },
                    { item = 0x10, price = { 500, 500, 500, 500 }, type = "sword", maxUses = 46 } }
    local needs = { demands = { { id = "sustain", kind = "sustain", need = 1 } },
                    answers = { [0x03] = { sustain = true } }, strength = {} }
    local g = fakeGame({ cap = 2, gold = 10000, stock = stock, random = cycle({ 0.1 }),
                         chapters = { { id = 1, needs = needs } } })
    -- Unit 3 holds a seal the game accepts; the roster re-read after the shop still has it.
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[3].level = 10
        r[3].items = { { id = 0x88, kind = "other", uses = 1, promotes = true } }
        return r
    end
    Campaign.run(g.api)
    local d = g.deployed[1]
    check(table.concat(d, ","), "1,3", "forced first, then the unit answering the map's demand")
    check(g.needsAsked, 1, "the needs are read once per chapter start")
    check(g.arms and g.arms[2] and g.arms[2][1] and g.arms[2][1].id, 0x10,
        "the pick is told which item arms the unarmed unit it could field")
    check(g.arms and g.arms[3], nil, "and nothing for a unit no stock item arms")
    check(type(g.gives), "table", "the pick is also told what a donor hands over (Bot.arms' second result)")
    local who = {}
    for _, p in ipairs(g.bought) do who[#who + 1] = string.format("%d:%d", p.unit, p.item) end
    check(table.concat(who, ","), "1:108,3:108", "the shop buys for the deployed units only")
    check(table.concat(g.used, ","), "3", "a fielded unit holding a seal it accepts uses it")
    check(table.concat(g.calls, ","), "buy,buy,use", "without a convoy: the shop, then the seal")
    local ls = lines(g)
    local buys = ls[1].prep[1].buys
    check(#buys, 2, "the chapter's record lists what the shop bought")
    check(buys[1].unit .. ":" .. buys[1].item, "1:108", "each buy names its unit and item")
    local rec = ls[1].prep[1].shop
    check(rec.gold_before, 10000, "the shop record keeps the gold before")
    check(#rec.bought, 2, "the shop record lists each purchase")
    check(rec.bought[1].item .. ":" .. rec.bought[1].for_charId .. ":" .. rec.bought[1].price
        .. ":" .. rec.bought[1].why, "108:1:300:essential", "with its buyer, price and why")
    check(rec.reserve, 600, "and the reserve: the 600 the essentials took")
    check(#rec.sold, 0, "no sale: the purse covers the plan")
    check(rec.gold_after, 9400, "and the purse read back after")
    check(ls[1].team.reasons[2].why, "covers", "the record says why each unit was fielded")
    check(ls[1].demands[1].id, "sustain", "and what the map asked")
    -- the whole pick goes to the attempt's record (fwd1 A): the benched too, and what each
    -- unit answers, which only the worker's log said
    local pick = g.plays[1].pick
    check(pick and pick.cap, 2, "the pick: the cap")
    check(pick and pick.demands[1].id, "sustain", "the pick: what the map asked")
    local by = {}
    for _, u in ipairs(pick and pick.units or {}) do by[u.charId] = u end
    check(by[3] and by[3].why, "covers", "the pick: why a unit was fielded")
    check(by[3] and table.concat(by[3].answers, ","), "sustain", "the pick: what it answers")
    check(by[3] and table.concat(by[3].covers, ","), "sustain", "the pick: what it covered")
    check(by[2] and by[2].why, "benched", "the pick: a unit left out is in it")
    check(by[2] and #by[2].answers, 0, "the pick: and answers nothing")
    check(pick and #pick.uncovered, 0, "the pick: every demand with an answerer has one fielded")
end
test_between_deploys_shops_promotes()

-- ADR 0534: a story prep a skirmish may follow (the carried team has a trainee behind its curve)
-- stocks the convoy by weapon type: a cheap copy for the armed escort and for at most
-- SKIRMISH_TRAINEES of the carried fighters holding the type only costly, whoever the stop then
-- trains; with no trainee behind it buys none.
local function test_a_story_prep_stocks_the_next_skirmish()
    local function bag() return { { id = 0x17, kind = "weapon", type = "lance", uses = 30,
                                    maxUses = 30, might = 14, usable = true, usePrice = 60 } } end
    local stock = { { item = 0x14, type = "lance", kind = "weapon", maxUses = 46, might = 7, usePrice = 8,
                      price = { 368, 368, 368, 368, 368 } } }
    local function play(levels, o)
        o = o or {}
        -- the carried team is the first unit, the curve (Bot.trainees): any other unit behind it may train
        local g = fakeGame({ cap = o.cap, gold = o.gold or 10000, stock = stock, random = cycle({ 0.1 }),
                             convoy = o.convoy or {}, chapters = { { id = 2, carried = { 1 } } } })
        g.api.roster = function()
            local out = {}
            for i, l in ipairs(levels) do
                -- built as the harness's api.roster builds every unit, the benched ones too
                out[i] = { id = i, charId = i, classId = 2, level = l, expLevel = l, exp = 0, promoted = false,
                           canUse = { [0x14] = true, [0x17] = true }, items = bag() }
            end
            return out
        end
        g.api.growth = function()
            local out = {}
            for i, l in ipairs(levels) do
                out[i] = { charId = i, level = l, expLevel = l, exp = 0, promoted = false, onField = true }
            end
            return out
        end
        if o.giveFails then g.api.give = function() return nil, "the convoy refuses" end end
        Campaign.run(g.api)
        local count = 0
        for _, p in ipairs(g.bought) do
            if p.item == 0x14 then count = count + 1 end
        end
        return count, lines(g), g
    end
    local bought, ls, g = play({ 9, 1 })
    check(bought, 2, "stock: the escort and the trainee are each owed an Iron Lance")
    local rec = ls[1].prep[1].shop.bought[1]
    check(rec and rec.why, "stock", "stock: the shop record says why")
    check(table.concat(g.calls, ","), "buy,give,buy,give", "stock: each goes on to the convoy")
    check(play({ 9, 9 }), 0, "stock: no trainee behind the curve, no skirmish, nothing bought")
    -- by type, not by a predicted unit: five fighters hold only a Silver Lance, the stock covers the
    -- escort and SKIRMISH_TRAINEES of the rest, whichever the stop later trains
    check(play({ 9, 1, 1, 1, 1 }), 1 + Campaign.SKIRMISH_TRAINEES,
          "stock: the escort and SKIRMISH_TRAINEES of the four are stocked, no more")
    -- a copy already in the convoy counts toward them
    local copy = { id = 0x14, kind = "weapon", type = "lance", uses = 46, maxUses = 46, might = 7, usePrice = 8,
                   ["for"] = { [1] = { usable = true }, [2] = { usable = true }, [3] = { usable = true },
                               [4] = { usable = true }, [5] = { usable = true } } }
    check(play({ 9, 1, 1, 1, 1 }, { convoy = { copy } }), Campaign.SKIRMISH_TRAINEES,
          "stock: a copy waiting in the convoy is one of them")
    -- a benched fighter is owed a copy as well (the roster rows the harness gives every unit)
    check(play({ 9, 1, 1 }, { cap = 1 }), 3, "stock: the benched fighters are owed a copy too")
    -- a convoy that refuses the weapon: the record says it was not stored
    local _, refused = play({ 9, 1 }, { giveFails = true })
    local first = refused[1].prep[1].shop.bought[1]
    check(first and first.stored, false, "stock: a weapon the convoy refused is recorded as not stored")
end
test_a_story_prep_stocks_the_next_skirmish()

-- ADR 0534: the stock is read after the sales (a gem taken out of a full convoy leaves it a slot),
-- not before them: built before, the convoy is still full and the Iron Lance is not bought.
local function test_the_stock_reads_the_convoy_after_the_sales()
    local keys = { { item = 0x69, price = { 300, 300, 300 }, kind = "key", maxUses = 1,
                     opens = { [1] = { chests = true }, [2] = { chests = true } } },
                   { item = 0x14, type = "lance", kind = "weapon", maxUses = 46, might = 7, usePrice = 8,
                     price = { 368, 368, 368 } } }
    local needs = { demands = { { id = "chests", kind = "chests", need = 1, locks = 2 } },
                    answers = {}, strength = {} }
    local gem = { id = 0x74, kind = "money", uses = 1, sell = 10000,
                  ["for"] = { [1] = { opens = { chests = false, doors = false } } } }
    local held = { gem }
    for i = 2, 100 do held[i] = { id = 0x70, kind = "other", uses = 1, ["for"] = {} } end
    local g = fakeGame({ cap = 1, gold = 160, stock = keys, random = cycle({ 0.1 }), convoy = held,
                         chapters = { { id = 19, needs = needs, carried = { 1 } } } })
    local function silver() return { { id = 0x17, kind = "weapon", type = "lance", uses = 30, maxUses = 30,
                                       might = 14, usable = true, usePrice = 60 } } end
    g.api.roster = function()
        return { { id = 1, charId = 1, classId = 2, level = 9, expLevel = 9, exp = 0, promoted = false,
                   canUse = { [0x14] = true, [0x17] = true }, items = silver() },
                 { id = 2, charId = 2, classId = 2, level = 1, expLevel = 1, exp = 0, promoted = false,
                   canUse = { [0x14] = true, [0x17] = true }, items = silver() } }
    end
    g.api.growth = function()
        return { { charId = 1, level = 9, expLevel = 9, exp = 0, promoted = false, onField = true },
                 { charId = 2, level = 1, expLevel = 1, exp = 0, promoted = false, onField = true } }
    end
    local store = g.api.convoy
    g.api.convoy = function(r)
        local out = store(r)
        local taken = 0
        for _, c in ipairs(g.calls) do
            if c == "take" then taken = taken + 1 end
        end
        local list = {}
        for i = taken + 1, #out do list[#list + 1] = out[i] end
        return list
    end
    Campaign.run(g.api)
    local lances = 0
    for _, p in ipairs(g.bought) do
        if p.item == 0x14 then lances = lances + 1 end
    end
    check(lances, 1, "stock: the slot the sale freed in the convoy is used")
end
test_the_stock_reads_the_convoy_after_the_sales()

-- The hoard's upgrade into a full bag: the item it replaces goes to the convoy first (the shop
-- record's `stored`), then the buy; the record's price is what the purse paid, not the listing.
local function test_between_stores_to_make_room_and_records_the_paid_price()
    local iron = { id = 0x10, kind = "weapon", type = "sword", usable = true, uses = 40,
                   maxUses = 40, might = 5, hit = 90, crit = 0 }
    local stock = { { item = 0x11, price = { 450, 450, 450, 450 }, kind = "weapon", type = "sword",
                      maxUses = 40, might = 9, hit = 80, crit = 0 } }
    local g = fakeGame({ cap = 1, gold = 10000, stock = stock, random = cycle({ 0.1 }),
                         convoy = {}, chapters = { { id = 1 } } })
    g.api.roster = function()
        local r = roster()
        r[1].canUse = { [0x11] = true }
        r[1].items = { iron, iron, iron, iron, iron }
        return r
    end
    g.api.convoy = function() return {} end
    -- the game charges two thirds of the listing, as the world map's shop did in the replay
    g.api.buy = function(p)
        g.bought[#g.bought + 1] = p
        g.calls[#g.calls + 1] = "buy"
        g.gold = (g.gold or 10000) - p.price * 2 // 3
        return true
    end
    g.api.gold = function() return g.gold or 10000 end
    Campaign.run(g.api)
    local rec = lines(g)[1].prep[1].shop
    check(table.concat(g.calls, ","), "give,buy", "a full bag gives to the convoy, then buys")
    check(#rec.stored, 1, "the record lists what went to the convoy")
    check(rec.stored[1].item .. ":" .. rec.stored[1].from_charId, "16:1", "its item and holder")
    check(rec.bought[1].price, 300, "the price is what the purse paid")
    check(rec.bought[1].listed, 450, "the listing is kept beside it")
    check(rec.gold_after, 9700, "and gold after is the purse")
end
test_between_stores_to_make_room_and_records_the_paid_price()

-- The convoy (the party plan's PR 2): a fielded unit takes its weapon from the convoy before
-- the shop, so the shop buys none of it; a seal comes out after the shop and is used; the
-- chapter's record lists every act; a failed take stops the campaign with its reason.
local function test_between_takes_from_the_convoy()
    local elfire = { id = 0x39, kind = "weapon", type = "anima", rank = 2, uses = 30, maxUses = 30,
                     ["for"] = { [0x01] = { usable = true } } }
    local crest = { id = 0x65, kind = "other", uses = 1, ["for"] = { [0x01] = { promotes = true } } }
    local stock = { { item = 0x38, price = { 500, 500, 500, 500 }, type = "anima", maxUses = 40 } }
    -- takeFails: true fails every take, an item id fails only that item's
    local function game(takeFails)
        local g = fakeGame({ cap = 1, gold = 10000, stock = stock, random = cycle({ 0.1 }),
                             convoy = {}, chapters = { { id = 1 } } })
        local bag, store = {}, { elfire, crest }
        g.api.roster = function()
            local r = roster()
            r[1].canUse = { [0x38] = true }
            r[1].level = 10
            r[1].items = {}
            for i, it in ipairs(bag) do r[1].items[i] = it end
            return r
        end
        g.api.convoy = function() return store end
        g.api.take = function(a)
            g.calls[#g.calls + 1] = "take"
            if takeFails == true or takeFails == a.item then return nil, "the bag is full" end
            for i, it in ipairs(store) do
                if it.id == a.item then
                    local h = {}
                    for k, v in pairs(it) do h[k] = v end
                    local f = it["for"][a.unit]
                    h.usable, h.promotes = f.usable, f.promotes
                    bag[#bag + 1] = h
                    table.remove(store, i)
                    break
                end
            end
            return true
        end
        return g
    end
    local g = game(false)
    Campaign.run(g.api)
    check(g.arms and g.arms[1] and g.arms[1][1] and g.arms[1][1].uses, 30,
        "the pick reads the lord holding the convoy's Elfire at its own uses")
    check(#g.bought, 0, "the convoy armed the lord: the shop buys no tome")
    check(table.concat(g.calls, ","), "take,take,use", "the tome, then the crest taken and used")
    check(table.concat(g.used, ","), "1", "the lord uses the crest")
    local ls = lines(g)
    local said = {}
    local prep = (ls[1].prep or {})[1] or {}
    check(prep.attempt, 1, "the record's prep names its attempt")
    for _, a in ipairs(prep.supply or {}) do said[#said + 1] = a.act .. ":" .. a.item end
    check(table.concat(said, ","), "take:57,take:101,use:101", "the record lists every act")
    local f = game(true)
    local ok, why = Campaign.run(f.api)
    check(ok, false, "a failed take stops the campaign")
    check(why and why:find("supply: take 0x01 item 0x39: the bag is full", 1, true) ~= nil, true,
        "and says which act and why: " .. tostring(why))
    -- the crest's take fails after the Elfire's ran: the record keeps the Elfire's (review of
    -- #624; fails on a between() that records no prep for a failed attempt)
    local c = game(0x65)
    check(select(1, Campaign.run(c.api)), false, "a failed crest take stops the campaign")
    local cprep = (lines(c)[1].prep or {})[1] or {}
    local done = {}
    for _, a in ipairs(cprep.supply or {}) do done[#done + 1] = a.act .. ":" .. a.item end
    check(cprep.attempt, 1, "a failed prep is still on the record")
    check(table.concat(done, ","), "take:57", "with the acts that ran before the failed one")
end
test_between_takes_from_the_convoy()

-- #711 (vanilla Ch19: six chests, a White Gem held and 160 gold): a wanted plan the purse cannot
-- pay sells the money item first, through the shop screen, and the keys are bought after it. The
-- record keeps the sale. Each check fails on a between() that never sells: the keys are skipped
-- (the purse is short) and `sold` stays empty.
local function test_between_sells_a_gem_for_the_wanted_keys()
    local keys = { { item = 0x69, price = { 300, 300, 300, 300 }, kind = "key", maxUses = 1,
                     opens = { [1] = { chests = true }, [2] = { chests = true } } } }
    local needs = { demands = { { id = "chests", kind = "chests", need = 1, locks = 2 } },
                    answers = {}, strength = {} }
    local function gem(where)
        return { id = 0x74, kind = "money", uses = 1, sell = 10000, ["for"] = {
            [1] = { opens = { chests = false, doors = false } } }, where = where }
    end
    local function game(held)
        local g = fakeGame({ cap = 1, gold = 160, stock = keys, random = cycle({ 0.1 }),
                             convoy = held == "convoy" and { gem() } or {},
                             chapters = { { id = 19, needs = needs } } })
        local base = g.api.roster
        g.api.roster = function()
            local r = base()
            r[1].items = held == "bag" and { gem() } or {}
            return r
        end
        local store = g.api.convoy
        g.api.convoy = function(r)
            local out = store(r)
            -- a taken gem leaves the convoy and sits in the bag from then on
            if held == "convoy" then
                for _, c in ipairs(g.calls) do
                    if c == "take" then out = {} end
                end
            end
            return out
        end
        return g
    end
    local g = game("bag")
    Campaign.run(g.api)
    check(table.concat(g.calls, ","), "sell,buy,buy", "a gem in a bag is sold, then the two keys are bought")
    local rec = lines(g)[1].prep[1].shop
    check(#rec.sold, 1, "the shop record lists the sale")
    check(rec.sold[1].item .. ":" .. rec.sold[1].price .. ":" .. rec.sold[1].from_charId,
        "116:10000:1", "its item, the purse's rise and the unit it was sold from")
    check(rec.gold_before, 160, "the record's gold before is the purse before the sale")
    check(rec.gold_after, 160 + 10000 - 600, "and after is the purse once the keys are paid")
    check(#rec.bought, 2, "both keys are bought")
    -- the same gem in the convoy: taken to the unit with room, then sold from its bag
    local c = game("convoy")
    Campaign.run(c.api)
    check(table.concat(c.calls, ","), "take,sell,buy,buy", "a convoy gem is taken, sold, and the keys bought")
    check(c.sold and c.sold[1].unit, 1, "it is sold from the bag it was taken to")
    -- a purse that covers the plan sells nothing
    local rich = game("bag")
    rich.api.gold = function() return 5000 end
    Campaign.run(rich.api)
    check(rich.sold, nil, "a purse that pays the plan sells nothing")
end
test_between_sells_a_gem_for_the_wanted_keys()

-- #764 (vanilla Ch13 of s4003: 170 gold, no money item, an unarmed Paladin): with no money item
-- left, a weapon no one can use is sold for the weapon of a unit that holds none, then the
-- weapon is bought. Fails on a between() that passes no spareWeapons flag to Bot.sales.
local function test_between_sells_dead_stock_for_an_unarmed_units_weapon()
    local lance = { item = 0x14, price = { 400, 400, 400, 400 }, kind = "weapon", type = "lance", maxUses = 45 }
    local axe = { id = 0x1F, kind = "weapon", type = "axe", rank = 1, uses = 20, maxUses = 40, sell = 300,
                  ["for"] = { [1] = { usable = false } } }
    local g = fakeGame({ cap = 1, gold = 160, stock = { lance }, random = cycle({ 0.1 }),
                         convoy = { axe }, chapters = { { id = 13, needs = { demands = {}, answers = {}, strength = {} } } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[1].items = {}
        r[1].canUse = { [0x14] = true }
        return r
    end
    local store = g.api.convoy
    g.api.convoy = function(r)
        local out, bags = store(r)
        for _, c in ipairs(g.calls) do
            if c == "take" then return {}, bags end
        end
        return out, bags
    end
    Campaign.run(g.api)
    check(table.concat(g.calls, ","), "take,sell,buy", "the dead axe is taken, sold, and the lance bought")
    local rec = lines(g)[1].prep[1].shop
    check(#rec.sold, 1, "the shop record lists the sale")
end
test_between_sells_dead_stock_for_an_unarmed_units_weapon()

-- #711: a sale frees a slot, so the wanted plan grows after it; the plan is priced again against
-- the new purse and bags and sold for again while it is short. Unit 1 holds three keepsakes and a
-- 250 gem (one free slot, so one key wanted of two, 300 against 100 gold); selling the gem leaves
-- two slots and a 600 plan against 350 gold, so the convoy's second 250 gem goes too. Fails on a
-- between() that prices the plan once: one sale, one key.
local function test_between_prices_the_plan_again_after_a_sale()
    local keys = { { item = 0x69, price = { 300, 300, 300, 300 }, kind = "key", maxUses = 1,
                     opens = { [1] = { chests = true } } } }
    local needs = { demands = { { id = "chests", kind = "chests", need = 1, locks = 2 } },
                    answers = {}, strength = {} }
    local function gem(id)
        return { id = id, kind = "money", uses = 1, sell = 250,
                 ["for"] = { [1] = { opens = { chests = false, doors = false } } } }
    end
    local junk = { id = 0x20, kind = "other", uses = 1, ["for"] = { [1] = { opens = {} } } }
    local g = fakeGame({ cap = 1, gold = 100, stock = keys, random = cycle({ 0.1 }), convoy = {},
                         chapters = { { id = 19, needs = needs } } })
    local gemA, convoyB, bagB = true, true, false
    g.api.roster = function()
        local r = roster()
        r[1].items = { junk, junk, junk }
        if gemA then r[1].items[#r[1].items + 1] = gem(0x74) end
        if bagB then r[1].items[#r[1].items + 1] = gem(0x75) end
        return r
    end
    g.api.convoy = function() return convoyB and { gem(0x75) } or {} end
    g.api.take = function(a)
        g.calls[#g.calls + 1] = "take"
        convoyB, bagB = false, true
        return true
    end
    local base = g.api.sell
    g.api.sell = function(a)
        if a.item == 0x74 then gemA = false else bagB = false end
        return base(a)
    end
    Campaign.run(g.api)
    check(table.concat(g.calls, ","), "sell,take,sell,buy,buy", "one gem sold, the plan grown, the convoy's gem sold, both keys bought")
    check(#lines(g)[1].prep[1].shop.sold, 2, "the record lists both sales")
end
test_between_prices_the_plan_again_after_a_sale()

-- #711: the key reserve applies in a chapter with no chests, and so may be what a sale funds (the
-- key stock is what Ch19 lacked; a gem's sell price does not change by waiting). A resumed start
-- that remembers six chests, a gem in a bag and no gold: the gem is sold, the keys are bought.
local function test_the_reserve_in_a_chestless_chapter_may_fund_a_sale()
    local keys = { { item = 0x69, price = { 300, 300, 300, 300 }, kind = "key", maxUses = 1,
                     opens = { [1] = { chests = true } } } }
    local g = fakeGame({ cap = 1, gold = 0, stock = keys, random = cycle({ 0.1 }), convoy = {},
                         chapters = { { id = 17, chests = 6 } } })
    local gemHeld = true
    g.api.roster = function()
        local r = roster()
        r[1].items = gemHeld and { { id = 0x74, kind = "money", uses = 1, sell = 10000,
                                     ["for"] = { [1] = { opens = { chests = false } } } } } or {}
        return r
    end
    local base = g.api.sell
    g.api.sell = function(a) gemHeld = false; return base(a) end
    Campaign.run(g.api)
    local rec = lines(g)[1].prep[1].shop
    check(#rec.sold, 1, "the reserve's keys are paid for by selling the gem")
    check(#rec.bought, 5, "and the five slots the bag has are filled with keys")
    check(rec.bought[1].why, "key", "bought as keys")
end
test_the_reserve_in_a_chestless_chapter_may_fund_a_sale()

-- #711: the campaign remembers the most chest tiles any chapter it has played had, keeps it in
-- every start record, and the next chapter with no chests still wants that many keys. Fails on
-- a campaign that keeps no `chests`: ch 6's record says nothing and its prep wants no key.
local function test_the_campaign_remembers_its_most_chests()
    local keys = { { item = 0x69, price = { 300, 300, 300, 300 }, kind = "key", maxUses = 1,
                     opens = { [1] = { chests = true } } } }
    local six = { demands = { { id = "chests", kind = "chests", need = 1, locks = 6 } },
                  answers = {}, strength = {} }
    local g = fakeGame({ cap = 1, gold = 0, stock = keys, random = cycle({ 0.1 }), convoy = {},
                         chapters = { { id = 5, needs = six }, { id = 6 }, { id = 7 } } })
    Campaign.run(g.api)
    check(g.records[5].chests, 0, "the start of the six-chest chapter: none seen before it")
    check(g.records[6].chests, 6, "the next start keeps the six")
    check(g.records[7].chests, 6, "and the one after it, though ch 6 had none")
    local ls = lines(g)
    check((ls[2].prep[1].short or {}).chests, 6, "ch 6 has no chest and still wants six keys")
    -- a resumed start brings the memory in (harness.lua api.arrive reads the record's `chests`)
    local r = fakeGame({ cap = 1, gold = 0, stock = keys, random = cycle({ 0.1 }), convoy = {},
                         chapters = { { id = 8, chests = 4 } } })
    Campaign.run(r.api)
    check((lines(r)[1].prep[1].short or {}).chests, 4, "a resumed start's memory is the reserve")
end
test_the_campaign_remembers_its_most_chests()

-- ADR 0417: each saved start names the bots that played the chapters before it. New Game's
-- first map: none; every later start this run reaches: this run's bot after the start's own; a
-- resumed start whose record never kept them stays unknown. Fails on a startRecord with no bots.
local function test_each_start_names_the_bots_before_it()
    local function run(first, instrument)
        local g = fakeGame({ chapters = { { id = 0, bots = first }, { id = 1 }, { id = 2 } } })
        g.api.info.instrument = instrument
        Campaign.run(g.api)
        return g.records
    end
    local r = run({}, "new+v2")
    check(Json.encode(r[0].bots), "[]", "New Game's first map: no bot played before it")
    check(table.concat(r[1].bots, ","), "new+v2", "the next start: this run's bot")
    check(table.concat(r[2].bots, ","), "new+v2", "each version once in a row")
    local g = fakeGame({ chapters = { { id = 0, bots = { "old+v2" } }, { id = 1 } } })
    g.api.info.instrument = "new+v2"
    Campaign.run(g.api)
    check(table.concat(lines(g)[2].start_bots, ","), "old+v2,new+v2",
          "each chapter line names who played up to its start (records_of judges it)")
    r = run({ "old+v2" }, "new+v2")
    check(table.concat(r[0].bots, ","), "old+v2", "a resumed start keeps its own record")
    check(table.concat(r[1].bots, ","), "old+v2,new+v2", "then this run's bot after it")
    r = run(nil, "new+v2")
    check(r[1].bots, nil, "a start resumed from a record that never kept them stays unknown")
    r = run({}, nil)
    check(table.concat(r[1].bots, ","), "unversioned", "a run with no version says so")
end
test_each_start_names_the_bots_before_it()

-- Rule A (#510 comment 6896261936): the benched units' bags reach Bot.supply, so a booster on
-- a unit left out of the map goes to the convoy. Fails on a between() that hands Bot.supply
-- the fielded units only.
local function test_between_hands_the_benched_to_the_supply()
    local g = fakeGame({ cap = 1, gold = 0, stock = {}, random = cycle({ 0.1 }), convoy = {},
                         chapters = { { id = 1 } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[4].items = { { id = 0x5E, kind = "other", uses = 1, use = "booster",
                         ["for"] = { [0x01] = { gains = true } } } }
        return r
    end
    local gave = {}
    g.api.give = function(a)
        gave[#gave + 1] = string.format("%d:%X", a.unit, a.item)
        return true
    end
    Campaign.run(g.api)
    check(table.concat(g.deployed[1], ","), "1", "only the lord is fielded")
    check(table.concat(gave, ","), "4:5E", "the benched unit's booster goes to the convoy")
end
test_between_hands_the_benched_to_the_supply()

-- The shop serves the fielded in roster order, the order Bot.arms reads them in before the
-- pick, not deploy order: the forced unit in slot 2 is fielded first and still buys second.
-- Fails on a between() that walks team.deploy.
local function test_between_serves_the_fielded_in_roster_order()
    local stock = { { item = 0x6C, price = { 300, 300, 300, 300 }, vulnerary = true } }
    local needs = { demands = { { id = "sustain", kind = "sustain", need = 1 } },
                    answers = { [0x01] = { sustain = true } }, strength = {} }
    local g = fakeGame({ cap = 2, gold = 10000, stock = stock, random = cycle({ 0.1 }),
                         chapters = { { id = 1, needs = needs } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[1].forced, r[2].forced = false, true
        return r
    end
    Campaign.run(g.api)
    check(table.concat(g.deployed[1], ","), "2,1", "deploy order: the forced unit first")
    local who = {}
    for _, p in ipairs(g.bought) do who[#who + 1] = p.unit end
    check(table.concat(who, ","), "1,2", "the shop buys in roster order")
end
test_between_serves_the_fielded_in_roster_order()

-- The chapter-start record keeps each item's uses left and the convoy (#510 party plan, PR 1):
-- a later start can tell a broken tome from a fresh one, and what the convoy holds.
local function test_the_saved_start_lists_uses_and_the_convoy()
    local snap = { gold = 900,
                   party = { { charId = 2, classId = 5, level = 3,
                               items = { { id = 0x4D, uses = 0 }, { id = 0x6C, uses = 3 } } } },
                   convoy = { { id = 0x82, uses = 1 }, { id = 0x10, uses = 40 } },
                   shops = { "armory" } }
    local g = fakeGame({ game = "vanilla", snapshot = snap, chapters = { { id = 9 } } })
    Campaign.run(g.api)
    local r = g.records[9]
    check(r.game .. r.chapter .. r.gold, "vanilla9900", "the record names the game, chapter and gold")
    check(r.party[1].items[1].id .. "x" .. r.party[1].items[1].uses, "77x0",
          "a unit's item carries its uses left")
    check(#r.convoy, 2, "the convoy's items are listed")
    check(r.convoy[2].id .. "x" .. r.convoy[2].uses, "16x40", "each with its uses")
    check(r.shops[1], "armory", "the open shops stay")
end
test_the_saved_start_lists_uses_and_the_convoy()

-- ADR 0402's rule passes a demand of another kind when an enemy class has fewer answerers: no
-- kept pick has shown it, so the record names the demand the day one does.
local function test_the_pick_names_a_demand_left_without_its_unit()
    local needs = { demands = { { id = "enemy:9", kind = "enemy", need = 1 },
                                { id = "chests", kind = "chests", need = 1 },
                                { id = "doors", kind = "doors", need = 1 } },
                    answers = { [0x02] = { ["enemy:9"] = true }, [0x03] = { chests = true },
                                [0x04] = { chests = true } }, strength = {} }
    local g = fakeGame({ cap = 2, chapters = { { id = 1, needs = needs } } })
    Campaign.run(g.api)
    check(table.concat(g.deployed[1], ","), "1,2", "the class's one answerer takes the last slot")
    check(table.concat(g.plays[1].pick.uncovered, ","), "chests",
          "the chests have two answerers, both benched; doors nobody answers are not listed")
end
test_the_pick_names_a_demand_left_without_its_unit()

local function test_no_prep_screen_picks_nothing()
    local g = fakeGame({ chapters = { { id = 1 } } })
    Campaign.run(g.api)
    check(#g.deployed, 0, "no cap, no prep screen: nothing is picked")
end
test_no_prep_screen_picks_nothing()

local function test_claims_followed_are_passed()
    local claims = { { id = "a", kind = "carry", unit = { 1 }, vs = "all" },
                     { id = "b", kind = "carry", unit = { 2 }, vs = "all" } }
    local g = fakeGame({ claims = claims, random = cycle({ 0.1, 0.9, 0.2, 0.7 }),
                         chapters = { { id = 1 } } })
    Campaign.run(g.api)
    local p = g.plays[1]
    local ids = {}
    for _, c in ipairs(p.claims) do ids[#ids + 1] = c.id end
    check(table.concat(ids, ","), table.concat(p.style.claims, ","),
        "the claims played are exactly the ones the style names")
end
test_claims_followed_are_passed()

local function test_draw_style_never_repeats_and_runs_out()

-- A claim the bot has no behaviour for (Bot.unplayed) plays the same followed or not, so it is
-- no part of a style: vanilla Ch5's four claims (arena, recruit, reinforcements, villages) made
-- 3 x 2^4 = 48 styles that played as 3 games, and the campaign gave up after replaying them.
local function test_unplayed_claims_are_no_part_of_a_style()
    local claims = { { id = "u", kind = "unmodelled", topic = "arena" },
                     { id = "k", kind = "kits", topic = "villages" },
                     { id = "c", kind = "carry", unit = { 1 }, vs = "all" } }
    local tried, n = {}, 0
    math.randomseed(7)
    while n <= 48 and Campaign.drawStyle(Bot, math.random, claims, 1, tried) do n = n + 1 end
    check(n, 6, "three aggressions x the one playable claim followed or not")
    for key in pairs(tried) do
        check(key:match("|(.*)"):find("[uk]") == nil, true, "no unplayed claim in a style: " .. key)
    end
end
test_unplayed_claims_are_no_part_of_a_style()
    local tried, keys = {}, {}
    for _ = 1, 3 do
        local style = Campaign.drawStyle(Bot, cycle({ 0.0, 0.0, 0.5, 0.99 }), {}, 1, tried)
        keys[#keys + 1] = style.aggression
    end
    table.sort(keys)
    check(table.concat(keys, ","), "bold,careful,even", "three draws, three different styles")
    check(Campaign.drawStyle(Bot, cycle({ 0.0 }), {}, 1, tried), nil, "every style tried: nil")
end
test_draw_style_never_repeats_and_runs_out()

local function test_cleared_team_is_carried()
    -- Units 2 and 4 both answer chapter 2's demand; 4 is carried from chapter 1, so it wins
    -- over the earlier joiner.
    local ch1 = { demands = { { id = "d1", kind = "fog", need = 1 } }, answers = { [0x04] = { d1 = true } },
                  strength = {} }
    local ch2 = { demands = { { id = "d2", kind = "fog", need = 1 } },
                  answers = { [0x02] = { d2 = true }, [0x04] = { d2 = true } }, strength = {} }
    local g = fakeGame({ cap = 2, chapters = { { id = 1, needs = ch1 }, { id = 2, needs = ch2 } } })
    Campaign.run(g.api)
    check(table.concat(g.deployed[1], ","), "1,4", "chapter 1 fields its answerer")
    check(table.concat(g.deployed[2], ","), "1,4", "chapter 2 keeps it: carried wins the tie")
end
test_cleared_team_is_carried()

local function test_ungrouped_class_stops_the_campaign()
    local g = fakeGame({ cap = 2, chapters = { { id = 1 } } })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        r[2].classId = 0x7E
        return r
    end
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a class with no team group stops the campaign")
    check(why:find("no team group") ~= nil, true, "and says so")
end
test_ungrouped_class_stops_the_campaign()

-- A prep screen whose Pick Units never opens is a crash, never a chapter without prep: the
-- bot must not field the whole roster and shop on the prep screen.
local function test_cap_failure_is_a_crash()
    local g = fakeGame({ cap = 2, chapters = { { id = 1 } } })
    g.api.cap = function() return nil, "Pick Units did not open" end
    local ok, why = Campaign.run(g.api)
    check(ok, false, "a cap failure stops the campaign")
    check(why:find("Pick Units did not open") ~= nil, true, "and says why")
    check(#g.plays, 0, "nothing is played on a prep screen it could not read")
end
test_cap_failure_is_a_crash()

-- A run resumed at chapter 2 (the pool, or --from) plays it as the whole campaign did: the
-- draws restart from (seed, chapter), and the start's record hands back the carried team.
local function test_resume_plays_as_the_campaign()
    local function seeded()
        local at = 0
        local values = { 0.1, 0.6, 0.3, 0.9, 0.5, 0.7 }
        return function() at = at + 1; return values[(at - 1) % #values + 1] end,
               function(ch) at = ch end
    end
    local ch1 = { demands = { { id = "d1", kind = "fog", need = 1 } }, answers = { [0x04] = { d1 = true } },
                  strength = {} }
    local ch2 = { demands = { { id = "d2", kind = "fog", need = 1 } },
                  answers = { [0x02] = { d2 = true }, [0x04] = { d2 = true } }, strength = {} }
    local r1, s1 = seeded()
    local full = fakeGame({ cap = 2, random = r1, seed = s1, chapters = {
        { id = 1, needs = ch1, outcomes = { "lost", "won" } }, { id = 2, needs = ch2 } } })
    Campaign.run(full.api)
    check(table.concat(full.seeds, ","), "1,2", "the draws restart at each chapter start")
    check(table.concat(full.carriedSaved[2], ","), "1,4", "chapter 2's start saves the team carried in")
    local r2, s2 = seeded()
    local resumed = fakeGame({ cap = 2, random = r2, seed = s2, chapters = {
        { id = 2, needs = ch2, carried = full.carriedSaved[2] } } })
    Campaign.run(resumed.api)
    check(Json.encode(resumed.plays[1].style), Json.encode(full.plays[3].style),
          "the resumed chapter 2 draws the campaign's style")
    check(table.concat(resumed.deployed[1], ","), table.concat(full.deployed[3], ","),
          "and picks the campaign's team: the carried unit wins the tie")
end
test_resume_plays_as_the_campaign()

-- A start saved before records kept the carried team resumes with none, and its chapter line
-- says so: that pick may not be the campaign's.
local function test_resume_without_a_carried_team_says_so()
    local g = fakeGame({ cap = 2, chapters = { { id = 3, carried = {}, carriedUnknown = true } } })
    Campaign.run(g.api)
    check(lines(g)[1].carried_unknown, true, "the chapter line marks the team unknown")
    check(#g.plays, 1, "and the chapter is played")
    check(g.saved[1], 3, "the start is saved again")
    check(g.carriedSaved[3], nil, "with its team still unknown, so the next resume says so too")
end
test_resume_without_a_carried_team_says_so()

-- A retry remembers what earlier failed attempts showed (#765, ADR 0467): attempt k >= 2 is
-- given style.memory = { attempts }, the timelines of attempts 1..k-1 (botrun's rec.timeline),
-- oldest first, and nothing else; attempt 1 none; one attempt alone (api.only) none either: the
-- pool's workers share no results. What a reader makes of them is timeline.lua's (its tests).
local function test_a_retry_is_given_the_earlier_timelines()
    local g = fakeGame { chapters = { { id = 1, outcomes = { "lost", "dead", "won" } } } }
    Campaign.run(g.api)
    check(#g.plays, 3, "three attempts")
    check(g.plays[1].style.memory, nil, "attempt 1 has no memory")
    local function tags(m)
        local out = {}
        for _, tl in ipairs(m and m.attempts or {}) do out[#out + 1] = tl.tag end
        return table.concat(out, ",")
    end
    check(tags(g.plays[2].style.memory), "1", "attempt 2: attempt 1's timeline")
    check(tags(g.plays[3].style.memory), "1,2", "attempt 3: both failures', oldest first")
    -- the job record's setup (#849): campaign.lua's prep rides on each timeline it keeps
    local kept = g.plays[3].style.memory.attempts[1]
    check(kept.setup.prep ~= nil and type(kept.setup.prep.buys), "table",
          "a kept timeline's setup carries the attempt's prep buys")
    local keys = {}
    for k in pairs(g.plays[3].style) do keys[#keys + 1] = k end
    table.sort(keys)
    -- (trainees rides on every attempt, the first too: who trains, Bot.trainees)
    check(table.concat(keys, ","), "aggression,claims,memory,sealAt,trainees",
          "the memory is the one field a retry adds (the hold reads it too)")
    check(pcall(Json.encode, g.plays[3].style), true, "the memory encodes as JSON")
    -- each failure's record keeps its style without the memory (the line's earlier failures are
    -- it), and says how many attempts it remembered
    local f = lines(g)[1].failures
    check(f[2].style.memory, nil, "a failure's style carries no copy of the memory")
    check(f[2].style.remembered, 1, "but says it remembered one attempt")
    check(f[1].style.remembered, nil, "and attempt 1 none")
    local alone = fakeGame { chapters = { { id = 1 } } }
    alone.api.only = 3
    Campaign.run(alone.api)
    check(alone.plays[1].style.memory, nil, "a pool attempt k has no earlier result to remember")
end
test_a_retry_is_given_the_earlier_timelines()

-- R9 step 3 (#849): a retry's prep starts each goal an earlier attempt lost with its holder on
-- the start tile it marches to soonest (Bot.formation, through the harness's Formation); the
-- first attempt asks for none; the placements ride on the timeline's setup.
local function test_a_retry_starts_a_lost_goals_holder_nearest_it()
    local lost = { { key = "visit:9,0", kind = "visit", x = 9, y = 0, turns = { { turn = 3, charId = 0x04 } },
                     ending = { how = "closed", turn = 5, why = "late" } } }
    local g = fakeGame { cap = 3, chapters = { { id = 1, outcomes = { "lost", "won" } } }, jobs = lost,
        view = { tiles = { { x = 0, y = 0 }, { x = 1, y = 0 }, { x = 4, y = 0 } },
                 units = { { charId = 0x01, x = 4, y = 0 }, { charId = 0x02, x = 1, y = 0 },
                           { charId = 0x04, x = 0, y = 0 } } },
        -- the march: the grid's distance to the goal
        sight = { march = function(_, goal)
            local f = {}
            for y = 0, 3 do
                f[y] = {}
                for x = 0, 9 do f[y][x] = math.abs(x - goal.x) + math.abs(y - goal.y) end
            end
            return f
        end } }
    Campaign.run(g.api)
    check(g.arranged[1], false, "attempt 1 has nothing lost: no Formation")
    local p = g.arranged[2] and g.arranged[2][1]
    -- (4,0) is the nearest start tile, but the forced lord stands on it: the game will not move him
    check(p and string.format("0x%02X %d,%d", p.charId, p.x, p.y), "0x04 1,0",
          "the retry starts the lost goal's holder on the nearest start tile it may take")
    check(g.arranged[2] and #g.arranged[2], 1, "only the holder is placed")
end
test_a_retry_starts_a_lost_goals_holder_nearest_it()

-- #765 review: a failed attempt whose record has no timeline is a crash, never a retry with a
-- smaller memory and nothing said.
local function test_a_record_without_a_timeline_crashes()
    local g = fakeGame { chapters = { { id = 1, outcomes = { "lost", "won" } } } }
    local play = g.api.play
    g.api.play = function(...)
        local rec = play(...)
        rec.timeline = nil
        return rec
    end
    local ok, why = Campaign.run(g.api)
    check(ok, false, "the campaign stops")
    check(tostring(why):find("no timeline", 1, true) ~= nil, true, "and says why")
    check(#g.plays, 1, "no retry is played")
    local l = lines(g)[1]
    check(l and l.outcome, "crashed", "the chapter's line is written, as every crash's")
    check(l and #l.failures, 1, "with the failed attempt in it")
end
test_a_record_without_a_timeline_crashes()

-- The retry cap (ADR 0399): every style tried, the styles are drawn again, up to MAX_ATTEMPTS
-- attempts a chapter start, while what is remembered keeps growing; then the chapter stops.
local function test_styles_are_drawn_again_up_to_the_cap()
    check(Campaign.MAX_ATTEMPTS, 12, "the cap is 12 a chapter start (Nicolas, 2026-11-10)")
    local outcomes = {}
    for i = 1, 12 do outcomes[i] = "lost" end
    local g = fakeGame({ game = "vanilla", chapters = { { id = 5, outcomes = outcomes } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "no clean clear in the cap stops the campaign")
    check(#g.plays, 12, "all 12 attempts are played, past the 3 styles (no claims)")
    check(why:find("12 attempts") ~= nil, true, "and it says the cap stopped it")
    local seen = {}
    for i = 1, 3 do seen[g.plays[i].style.aggression] = true end
    local n = 0
    for _ in pairs(seen) do n = n + 1 end
    check(n, 3, "every style is tried before one is drawn again")
    check(lines(g)[1].outcome, "bot_fault", "a vanilla chapter so stopped is a bot fault")
end
test_styles_are_drawn_again_up_to_the_cap()

-- Retries get different dice (ADR 0404): the loop advances the game's RNG (k - 1) * DICE_STRIDE
-- draws before attempt k's play, and hands the count to play for the record. Attempt 1 advances
-- none: every measured cell plays as it always did.
local function test_attempt_k_advances_the_dice_by_k_minus_1_strides()
    check(Campaign.DICE_STRIDE > 150, true, "the stride is more than a turn draws (one draw is absorbed)")
    local g = fakeGame({ chapters = { { id = 3, outcomes = { "lost", "lost", "lost", "won" } } } })
    Campaign.run(g.api)
    local st = Campaign.DICE_STRIDE
    check(table.concat(g.dice, ","), table.concat({ 0, st, 2 * st, 3 * st }, ","), "the advance is 0 for attempt 1 and (k - 1) strides after")
    for k, p in ipairs(g.plays) do
        check(p.dice, (k - 1) * Campaign.DICE_STRIDE, "attempt " .. k .. "'s play is told its dice")
    end
    local saved = Campaign.DICE_STRIDE
    Campaign.DICE_STRIDE = 5
    local h = fakeGame({ chapters = { { id = 3, outcomes = { "lost", "won" } } } })
    Campaign.run(h.api)
    Campaign.DICE_STRIDE = saved
    check(table.concat(h.dice, ","), "0,5", "the stride scales the advance")
end
test_attempt_k_advances_the_dice_by_k_minus_1_strides()

-- one attempt alone burns what the campaign's k-th try would; a diagnostic replay of it too
local function test_one_attempt_alone_advances_as_attempt_k()
    local alone = fakeGame({ chapters = { { id = 3 } } })
    alone.api.only = 3
    Campaign.run(alone.api)
    check(table.concat(alone.dice, ","), tostring(2 * Campaign.DICE_STRIDE), "attempt 3 alone advances two strides")
    check(alone.plays[1].dice, 2 * Campaign.DICE_STRIDE, "and its play is told")
    local first = fakeGame({ chapters = { { id = 3 } } })
    first.api.only = 1
    Campaign.run(first.api)
    check(table.concat(first.dice, ","), "0", "attempt 1 alone advances none")
    -- a replay burns what its original's record says (the diag line's dice_advanced), whatever
    -- its attempt number: the record's count, and 0 for a record from before ADR 0404 (the diag
    -- line of a pinned check is `{}`: harness.lua)
    local replay = fakeGame({ chapters = { { id = 3 } } })
    replay.api.only, replay.api.diag = 2, { ref = 1, mode = "deep", dice_advanced = 7 }
    Campaign.run(replay.api)
    check(table.concat(replay.dice, ","), "7", "a diagnostic replay of attempt 2 burns its record's dice")
    check(replay.plays[1].dice, 7, "and its play is told")
    local old = fakeGame({ chapters = { { id = 3 } } })
    old.api.only, old.api.diag = 3, { ref = 1, mode = "deep" }
    Campaign.run(old.api)
    check(table.concat(old.dice, ","), "0", "an old attempt-3 record (no dice_advanced) replays none")
    local pinned = fakeGame({ chapters = { { id = 3 } } })
    pinned.api.only, pinned.api.diag = 3, {}
    Campaign.run(pinned.api)
    check(table.concat(pinned.dice, ","), "0", "a pinned check (diag = {}) burns none")
end
test_one_attempt_alone_advances_as_attempt_k()

-- With different dice a style played again is a new try, so the chapter no longer stops when
-- every style has been played: it goes on to the cap (here 3 styles, one memory, 12 attempts).
local function test_a_chapter_runs_to_the_cap_past_every_style()
    local outcomes = {}
    for i = 1, 12 do outcomes[i] = "lost" end
    local g = fakeGame({ game = "vanilla", chapters = { { id = 5, outcomes = outcomes } } })
    local ok, why = Campaign.run(g.api)
    check(ok, false, "the chapter stops")
    check(#g.plays, 12, "all 12 attempts are played, memory or no new memory")
    check(why:find("12 attempts") ~= nil, true, "and the cap says so")
    check(lines(g)[1].outcome, "bot_fault", "a bot fault on vanilla")
end
test_a_chapter_runs_to_the_cap_past_every_style()

-- api.attempts bounds the retries in place of MAX_ATTEMPTS (montecarlo.py `resume --attempts`)
local function test_api_attempts_bounds_the_retries()
    local outcomes = {}
    for i = 1, 12 do outcomes[i] = "lost" end
    local g = fakeGame({ game = "vanilla", chapters = { { id = 5, outcomes = outcomes } } })
    g.api.attempts = 3
    local ok, why = Campaign.run(g.api)
    check(ok, false, "no clean clear in the bound stops the campaign")
    check(#g.plays, 3, "exactly 3 attempts are played")
    check(why, "chapter 5: no clean clear in 3 attempts, the cap lowered from 12",
          "it says 3 attempts and the lowered cap")
    -- a lowered cap is its own outcome, never the chapter's or the bot's verdict
    check(lines(g)[1].outcome, "capped", "the chapter line says capped, not bot_fault")
    check(lines(g)[2].outcome, "capped", "and so does the campaign line")
    local ours = fakeGame({ game = "ours", chapters = { { id = 5, outcomes = outcomes } } })
    ours.api.attempts = 2
    Campaign.run(ours.api)
    check(lines(ours)[1].outcome, "capped", "Manchego Stars: capped, not infeasible")
    local full = fakeGame({ game = "vanilla", chapters = { { id = 5, outcomes = outcomes } } })
    full.api.attempts = Campaign.MAX_ATTEMPTS
    Campaign.run(full.api)
    check(lines(full)[1].outcome, "bot_fault", "a bound equal to the cap is the cap: bot_fault")
    for _, bad in ipairs({ 0, -1, Campaign.MAX_ATTEMPTS + 1, 2.5 }) do
        local b = fakeGame({ chapters = { { id = 5 } } })
        b.api.attempts = bad
        local bok, err = pcall(Campaign.run, b.api)
        check(bok, false, "attempts " .. bad .. " is refused")
        check(tostring(err):find("attempts is " .. tostring(bad) .. ", and a chapter start gets 1 to 12", 1, true) ~= nil,
              true, "and the error names the value and the cap: " .. tostring(err))
    end
    local one = fakeGame({ game = "vanilla", chapters = { { id = 5, outcomes = outcomes } } })
    one.api.attempts = 1
    Campaign.run(one.api)
    check(#one.plays, 1, "a bound of 1 plays one attempt")
    local clear = fakeGame({ chapters = { { id = 5, outcomes = { "lost", "won" } }, { id = 6 } } })
    clear.api.attempts = 3
    check(Campaign.run(clear.api), true, "a clean clear inside the bound goes on")
end
test_api_attempts_bounds_the_retries()

-- The trainees (Bot.trainees) ride on the style each attempt plays: the fielded units behind the
-- team's level curve, never a benched one (it earns nothing in the chapter)
local function test_style_carries_the_trainees()
    local g = fakeGame({ chapters = { { id = 3 } }, cap = 4 })
    g.api.roster = function()
        local r = roster()
        for _, u in ipairs(r) do u.expLevel, u.exp, u.promoted = u.level, 0, false end
        return r
    end
    Campaign.run(g.api)
    local t = g.plays[1] and g.plays[1].style.trainees
    check(t and t.target, 3, "the curve: the team's median experience level (1, 3, 5, 9)")
    check(t and table.concat(t.ids, ","), "4", "the unit below the curve trains; the lord does not")
    -- a fifth unit at L1 past a cap of 4 stays benched: below the curve, yet no trainee here
    local b = fakeGame({ chapters = { { id = 3 } }, cap = 4 })
    b.api.roster = function()
        local r = roster()
        r[#r + 1] = { id = 5, charId = 0x05, classId = 5, level = 1, canUse = {}, items = {} }
        for _, u in ipairs(r) do u.expLevel, u.exp, u.promoted = u.level, 0, false end
        return r
    end
    Campaign.run(b.api)
    local p = b.plays[1]
    local fielded = {}
    for _, u in ipairs(p and p.pick and p.pick.units or {}) do
        if u.why ~= "benched" then fielded[u.charId] = true end
    end
    local benchedBehind = not fielded[0x04] or not fielded[0x05]
    check(benchedBehind, true, "a L1 unit is benched")
    local stray = false
    for _, id in ipairs(p and p.style.trainees.ids or {}) do
        if not fielded[id] then stray = true end
    end
    check(stray, false, "a benched unit is no trainee in the chapter")
end
test_style_carries_the_trainees()

-- Skirmishes (army growth): a fake world map. After chapter 1, arrive asks `skirmish` with
-- one band at node 9; a node answered is a skirmish arrival (chapter 40) until the stop is done.
-- `tries` scripts each skirmish try's outcome ("won" | "dead" | "lost"); a won one raises unit
-- 0x04 by `gain` levels (the trainee catching up).
local function skirmishGame(tries, growth, gain, cap, extra)
    local o = { chapters = { { id = 1 }, { id = 2 } }, cap = cap or 4 }
    for k, v in pairs(extra or {}) do o[k] = v end
    local g = fakeGame(o)
    local arrivals, story, n = 0, 0, 0
    g.restores, g.lines, g.skirmishPlays = 0, {}, {}
    local units = {}
    for i, u in ipairs(growth) do
        units[i] = {}
        for k, v in pairs(u) do units[i][k] = v end
    end
    g.api.growth = function()
        local out = {}
        for i, u in ipairs(units) do
            out[i] = {}
            for k, v in pairs(u) do out[i][k] = v end
        end
        return out
    end
    g.api.keep = function() return "worldmap" end
    g.api.restore = function(t) g.restores = g.restores + 1; g.restoredTo = t; return true end
    g.api.arrive = function(route, skirmish)
        arrivals = arrivals + 1
        if story >= 1 and skirmish and not g.stopDone then
            local node = skirmish(g.offer or { { node = 9, classId = 0x50 } })
            if node then g.phase = "skirmish"; return { chapter = 40, skirmish = { node = node } } end
            g.stopDone = true
        end
        story = story + 1
        g.stopDone, g.phase = nil, "story"
        if story > 2 then return "end" end
        g.at = story
        g.attempt = 0
        return { chapter = story }
    end
    local play = g.api.play
    g.api.play = function(style, claims, attempt, pick, dice)
        if style.skirmish then
            n = n + 1
            local out = tries[n] or "won"
            g.skirmishPlays[#g.skirmishPlays + 1] = { style = style, pick = pick, dice = dice,
                                                      after = story }
            local deaths = out == "won" and {} or { { charId = 0x04, faction = "blue" } }
            if out == "won" then
                for _, u in ipairs(units) do
                    if u.charId == 0x04 then
                        u.level, u.expLevel = u.level + (gain or 0), u.expLevel + (gain or 0)
                    end
                end
            end
            return { outcome = (out == "lost" or out == "crashed") and out or "won", turns = 5, deaths = deaths,
                     kills = { ["4"] = 3 }, trace = "s" .. n, steered = 2,
                     timeline = { try = n, setup = {} } }
        end
        return play(style, claims, attempt, pick, dice)
    end
    local emit = g.api.emit
    g.api.emit = function(line)
        if line:sub(1, #Campaign.SKIRMISH_PREFIX) == Campaign.SKIRMISH_PREFIX then
            g.lines[#g.lines + 1] = Json.decode(line:sub(#Campaign.SKIRMISH_PREFIX + 1))
        end
        return emit(line)
    end
    return g
end
local GROWING = {
    { charId = 0x01, level = 5, exp = 0, promoted = false, expLevel = 5, forced = true },
    { charId = 0x02, level = 3, exp = 0, promoted = false, expLevel = 3 },
    { charId = 0x03, level = 9, exp = 0, promoted = false, expLevel = 9 },
    { charId = 0x04, level = 1, exp = 0, promoted = false, expLevel = 1 },
}
local function after(g, ch)
    local out = {}
    for _, l in ipairs(g.lines) do if l.after_chapter == ch then out[#out + 1] = l end end
    return out
end

local function test_a_skirmish_trains_and_writes_its_own_line()
    -- the curve of 1, 3, 5, 9 is 3: only the level-1 unit is behind; one skirmish lifts it past
    local g = skirmishGame({ "won" }, GROWING, 3)
    Campaign.run(g.api)
    local first = after(g, 1)
    check(#first, 1, "skirmish: the stop ends once its trainee reaches the curve")
    local p = g.skirmishPlays[1]
    check(p and p.style.aggression, "careful", "skirmish: played careful")
    check(p and p.style.skirmish, true, "skirmish: the planner is told (its trainee progress)")
    -- the trainees, then SKIRMISH_ESCORTS escorts (the forced lord one of them), no more
    local claimed, fielded = {}, 0
    for _, u in ipairs(p and p.pick and p.pick.units or {}) do
        if u.why == "claim" then claimed[#claimed + 1] = u.charId end
        if u.why ~= "benched" then fielded = fielded + 1 end
    end
    table.sort(claimed)
    check(table.concat(claimed, ","), "2,3,4", "skirmish: the trainee and the strongest escorts")
    check(fielded, 1 + Campaign.SKIRMISH_ESCORTS, "skirmish: the trainees and their escorts only")
    local l = first[1] or {}
    check(l.outcome, "won", "skirmish: won")
    check(l.index, 1, "skirmish: the stop's first")
    check(l.node, 9, "skirmish: its node")
    check(l.reloads, 0, "skirmish: nothing reloaded")
    check(type(l.cpu_s), "number", "skirmish: its CPU")
    check(l.exp and #l.exp > 0, true, "skirmish: per-unit level and exp")
    local st = l.stop_trainees and l.stop_trainees[1] or {}
    check(st.charId == 0x04 and st.level_stop == 1 and st.level_now == 4, true,
          "skirmish: the stop's trainee, its level at the stop and now")
    check(l.tries and l.tries[1] and l.tries[1].steered, 2, "skirmish: each try says what the credit steered")
    check(g.restores, 0, "skirmish: a clean win is kept")
    -- never a chapter attempt: chapter 1's line says one attempt
    local ch1
    for _, e in ipairs(g.emitted) do
        local r = e:match("^CAMPAIGN (.*)$")
        r = r and Json.decode(r)
        if r and r.chapter == 1 then ch1 = r end
    end
    check(ch1 and ch1.attempts, 1, "skirmish: not counted as an attempt")
end
test_a_skirmish_trains_and_writes_its_own_line()

-- Every unit of the fake roster holds one weapon, and the world map's convoy is kept: the bags, the
-- convoy, and how many weapons went in (gives) and out (takes)
local function armBags(g)
    local stored, counts = {}, { gives = 0, takes = 0 }
    local function wpn(id) return { id = id, uses = 30, maxUses = 40, kind = "weapon", usable = true } end
    local bags = { [0x01] = { wpn(0x01) }, [0x02] = { wpn(0x02) }, [0x03] = { wpn(0x03) },
                   [0x04] = { wpn(0x04) } }
    g.api.roster = function()
        local r = roster()
        for _, u in ipairs(r) do
            u.items, u.expLevel, u.exp, u.promoted = {}, u.level, 0, false
            for _, it in ipairs(bags[u.charId] or {}) do u.items[#u.items + 1] = it end
        end
        return r
    end
    g.api.convoy = function() return stored end
    g.api.give = function(a)
        counts.gives = counts.gives + 1
        local bag = bags[a.unit]
        for i, it in ipairs(bag) do
            if it.id == a.item then table.remove(bag, i); stored[#stored + 1] = it; break end
        end
        return true
    end
    g.api.take = function(a)
        counts.takes = counts.takes + 1
        for i, it in ipairs(stored) do
            if it.id == a.item then table.remove(stored, i); table.insert(bags[a.unit], it); break end
        end
        return true
    end
    return bags, stored, counts
end

-- A game with a world map stop after each chapter but the last of `chapters` (2 by default):
-- `script(skirmish, g, story)` is what arrive asks there, returning the node to fight or nil; a
-- nil ends the stop. `skirmish(bands, refused, blocked)` is campaign.lua's `choose`.
local function stopGame(tries, growth, script, chapters)
    local list = {}
    for i = 1, chapters or 2 do list[i] = { id = i } end
    local g = skirmishGame(tries, growth, 0, nil, { chapters = list })
    local story = 0
    g.api.arrive = function(route, skirmish)
        if story >= 1 and story < (chapters or 2) and skirmish and not g.stopDone then
            local node = script(skirmish, g, story)
            if node then return { chapter = 40, skirmish = { node = node } } end
            g.stopDone = true
        end
        story = story + 1
        g.stopDone = nil
        if story > (chapters or 2) then return "end" end
        g.at, g.attempt = story, 0
        return { chapter = story }
    end
    return g
end

-- A band whose walk the game refuses (another band in the way) is written off as unreached, and
-- the stop asks again among the bands left: it trains on the next one
local function test_a_refused_band_gives_way_to_the_next()
    -- gain 0: the trainee stays behind, so the stop goes on after the first fight
    local asked, calls = {}, 0
    local g = stopGame({ "won", "won" }, GROWING, function(skirmish, g)
        calls = calls + 1
        local node
        if calls == 1 then
            asked[#asked + 1] = skirmish({ { node = 9, classId = 0x50 }, { node = 7, classId = 0x51 } })
            node = skirmish({ { node = 7, classId = 0x51 } }, "the lord does not move to node 9")
        else
            -- after a fight the lord stands elsewhere: the written-off band is offered again
            node = skirmish({ { node = 9, classId = 0x50 } })
            g.stopDone = true
        end
        asked[#asked + 1] = node
        return node
    end)
    Campaign.run(g.api)
    check(table.concat(asked, ","), "9,7,9", "the refused band gives way to the next, and comes back after a fight")
    local ls = after(g, 1)
    check(ls[1] and ls[1].outcome, "unreached", "the refused band's line: unreached")
    check(ls[1] and ls[1].node, 9, "at its node")
    check(ls[1] and ls[1].why, "the lord does not move to node 9", "and why")
    check(ls[2] and ls[2].node, 7, "the next band is fought")
    check(ls[2] and ls[2].outcome, "won", "and won")
    check(ls[3] and ls[3].node, 9, "then the written-off band, from where the lord stands now")
end
test_a_refused_band_gives_way_to_the_next()

-- The world map's node links: a chain 0-1-2-3 with a side road 1-4-3 (band nodes are walked
-- around when a way exists: worldmap_path.c sub_80BCCFC)
local LINKS = { [0] = { 1 }, [1] = { 0, 2, 4 }, [2] = { 1, 3 }, [3] = { 2, 4 }, [4] = { 1, 3 } }
local function test_blocking_bands_are_the_ones_on_every_way()
    check(Campaign.blockingBands(LINKS, 0, 3, { 2 }), nil, "a way round the band: nothing blocks")
    check(Campaign.blockingBands(LINKS, 0, 3, {}), nil, "no band: nothing blocks")
    check(table.concat(Campaign.blockingBands(LINKS, 0, 3, { 2, 4 }), ","), "2,4",
          "bands on both ways: either one gone opens a way")
    check(table.concat(Campaign.blockingBands(LINKS, 0, 3, { 1, 2 }), ","), "1",
          "a band on the only road out: it alone blocks")
    check(Campaign.blockingBands(LINKS, 0, 3, { 3 }), nil, "a band on the target does not block the walk")
    check(table.concat(Campaign.blockingBands(LINKS, 0, 3, { 2, 4, 9 }), ","), "2,4",
          "a band off the way is no blocker")
end
test_blocking_bands_are_the_ones_on_every_way()

local function test_blocking_bands_edge_cases()
    -- a chain 0-5-6-3 whose two bands both stand on the only road, and a band 9 off it: it takes
    -- both, and the one off the road is no blocker
    local chain = { [0] = { 5 }, [5] = { 0, 6 }, [6] = { 5, 3 }, [3] = { 6 }, [9] = { 7 }, [7] = { 9 } }
    check(table.concat(Campaign.blockingBands(chain, 0, 3, { 5, 6, 9 }), ","), "5,6",
          "it takes several: the bands on a route, not every band")
    -- a target no way reaches, bands or not: no band is to blame
    check(Campaign.blockingBands(chain, 0, 9, { 5 }), nil, "an unreachable target: nothing blocks")
    -- the game's search follows at most WM_ROUTE_STEPS steps
    local long = {}
    for n = 0, 16 do
        long[n] = {}
        if n > 0 then long[n][#long[n] + 1] = n - 1 end
        if n < 16 then long[n][#long[n] + 1] = n + 1 end
    end
    check(table.concat(Campaign.blockingBands(long, 0, 15, { 8 }), ","), "8",
          "a route of the game's longest length: a band on it blocks")
    check(Campaign.blockingBands(long, 0, 16, { 8 }), nil,
          "a route past the game's depth is no route: nothing blocks")
end
test_blocking_bands_edge_cases()

-- The walk to the next story node refused (a band on the way): the stop fights a band even when
-- it trains no more, with no trainee behind or the stop already done (runs l828)
local function test_a_blocked_walk_fights_a_band_the_stop_would_skip()
    local strong = { { charId = 0x01, level = 5, exp = 0, promoted = false, expLevel = 5, forced = true },
                     { charId = 0x03, level = 9, exp = 0, promoted = true, expLevel = 29 } }
    local asked = {}
    local g = stopGame({ "won" }, strong, function(skirmish, g)
        if #asked > 0 then return nil end
        local bands = { { node = 9, classId = 0x50 } }
        -- the stop's own question: no trainee behind, nothing to train
        asked[#asked + 1] = skirmish(bands) or "none"
        -- the story walk was refused: the same bands, asked as a clearing
        local node = skirmish(bands, nil, { 9 })
        asked[#asked + 1] = node or "none"
        return node
    end)
    local bags, _, counts = armBags(g)
    Campaign.run(g.api)
    check(table.concat(asked, ","), "none,9", "blocked: no trainee, yet the band on the way is fought")
    check(#g.skirmishPlays, 1, "blocked: one skirmish played")
    local ls = after(g, 1)
    check(ls[1] and ls[1].outcome, "won", "blocked: won")
    check(ls[1] and ls[1].blocked, true, "blocked: its line says it cleared the way")
    -- beaten, not trained on: every unit the cap allows (the fake's cap 4), none unarmed
    local fielded = 0
    for _, u in ipairs(g.skirmishPlays[1].pick.units or {}) do
        if u.why ~= "benched" then fielded = fielded + 1 end
    end
    check(fielded, 4, "blocked: the deploy cap fights, not the trainee wall of three")
    check(next(ls[1].escorts_unarmed or {}), nil, "blocked: no weapon put away")
    -- fails if blocked mode unarms again (between's `unarm`): the bags hold arms to put away
    check(counts.gives, 0, "blocked: no weapon goes to the convoy")
end
test_a_blocked_walk_fights_a_band_the_stop_would_skip()

local function test_a_blocked_walk_ignores_the_stops_cap()
    local asked, fought, cleared = {}, 0, false
    local g = stopGame({ "won", "won" }, GROWING, function(skirmish)
        local cap = Campaign.SKIRMISHES_PER_STOP
        -- a stop that has spent its skirmishes trains no more ...
        local node = skirmish({ { node = 9, classId = 0x50 } })
        if fought == 0 then asked[#asked + 1] = node or "none" end
        if fought < cap and node then
            fought = fought + 1
            return node
        end
        -- ... but a blocked walk still fights the band
        if cleared then return nil end
        cleared = true
        node = skirmish({ { node = 7, classId = 0x51 } }, nil, { 7 })
        asked[#asked + 1] = node or "none"
        return node
    end)
    Campaign.run(g.api)
    check(asked[#asked], 7, "blocked: asked after the stop's cap, the band on the way is fought")
    local ls = after(g, 1)
    check(#ls, Campaign.SKIRMISHES_PER_STOP + 1, "blocked: the cap's skirmishes and the clearing one")
    check(ls[#ls].blocked, true, "blocked: the last one cleared the way")
end
test_a_blocked_walk_ignores_the_stops_cap()

-- A band that blocks the story walk and was given up on (two tries lost) is fought again, on
-- later dice, until BLOCKED_ROUNDS rounds are spent
local function test_a_blocked_walk_fights_a_skipped_band_again()
    local asked, cleared = {}, false
    local g = stopGame({ "dead", "dead", "won" }, GROWING, function(skirmish)
        local bands = { { node = 9, classId = 0x50 } }
        local node = skirmish(bands)
        if node then return node end
        -- the first fight left the band skipped: the story walk is blocked by it
        if not cleared then
            cleared = true
            node = skirmish(bands, nil, { 9 })
            asked[#asked + 1] = node or "none"
            return node
        end
    end)
    Campaign.run(g.api)
    check(asked[1], 9, "blocked: the skipped band is fought again")
    local ls = after(g, 1)
    check(ls[1] and ls[1].outcome, "skipped", "blocked: the first round is skipped")
    check(ls[2] and ls[2].outcome, "won", "blocked: the next round wins")
    -- its first try is the third of the band: later dice than the two before it
    check(g.skirmishPlays[3] and g.skirmishPlays[3].dice ~= g.skirmishPlays[1].dice, true,
          "blocked: the retry plays on later dice")
    check(g.skirmishPlays[3] and g.skirmishPlays[3].style.memory ~= nil, true,
          "blocked: the retry remembers the failed tries")
    local tl = g.skirmishPlays[3] and g.skirmishPlays[3].style.memory.attempts[1]
    check(tl and tl.setup.prep ~= nil, true, "blocked: a skirmish try's timeline keeps its prep (#849)")
end
test_a_blocked_walk_fights_a_skipped_band_again()

-- The blocking band is fought first, not the first band shown (a training band may sit elsewhere)
local function test_a_blocked_walk_fights_the_blocking_band_first()
    local strong = { { charId = 0x01, level = 5, exp = 0, promoted = false, expLevel = 5, forced = true } }
    local asked = {}
    local g = stopGame({ "won" }, strong, function(skirmish)
        if #asked > 0 then return nil end
        local node = skirmish({ { node = 9, classId = 0x50 }, { node = 7, classId = 0x51 } }, nil, { 7 })
        asked[#asked + 1] = node or "none"
        return node
    end)
    Campaign.run(g.api)
    check(asked[1], 7, "blocked: the band on the way, not the first band shown")
    -- every band the way's blockers name is skipped out: no unrelated band stands in
    local rounds = {}
    local g2 = stopGame({ "dead", "dead", "dead", "dead", "dead", "dead", "dead", "dead" }, strong,
        function(skirmish)
            local node = skirmish({ { node = 9, classId = 0x50 }, { node = 7, classId = 0x51 } }, nil, { 7 })
            rounds[#rounds + 1] = node or "none"
            return node
        end)
    Campaign.run(g2.api)
    check(rounds[#rounds], "none", "blocked: the blocking band's rounds run out, the stop ends")
    for _, n in ipairs(rounds) do
        if n ~= "none" and n ~= 7 then check(n, 7, "blocked: only the blocking band is fought") end
    end
end
test_a_blocked_walk_fights_the_blocking_band_first()

-- Tries a band cost are counted as used, not assumed SKIRMISH_TRIES a round: a try that crashes
-- ends the round after one, and the next round is on the dice after it
local function test_a_blocked_walk_counts_the_tries_used()
    local asked, again = {}, false
    local g = stopGame({ "crashed", "won" }, GROWING, function(skirmish)
        local bands = { { node = 9, classId = 0x50 } }
        if again then return nil end
        local node = skirmish(bands)
        if node then return node end
        again = true
        return skirmish(bands, nil, { 9 })
    end)
    Campaign.run(g.api)
    check(#g.skirmishPlays, 2, "tries used: the crashed try, then the next round's first")
    check(g.skirmishPlays[2] and g.skirmishPlays[2].dice, Campaign.diceFor(2),
          "tries used: the next round is on the dice of the second try, not the third")
end
test_a_blocked_walk_counts_the_tries_used()

-- A band skipped at one stop that blocks the next is fought on later dice, remembering its failed
-- tries: the count and the memory live with the band, not the stop
local function test_a_skipped_band_keeps_its_tries_across_stops()
    local g = stopGame({ "dead", "dead", "won" }, GROWING, function(skirmish, g, story)
        local bands = { { node = 9, classId = 0x50 } }
        if story == 1 then return skirmish(bands) end
        if g.fought2 then return nil end
        g.fought2 = true
        return skirmish(bands, nil, { 9 })
    end, 3)
    Campaign.run(g.api)
    check(#g.skirmishPlays, 3, "across stops: two tries at the first stop, one at the next")
    check(g.skirmishPlays[3] and g.skirmishPlays[3].dice, Campaign.diceFor(3),
          "across stops: the band's third try is on the third try's dice")
    check(g.skirmishPlays[3] and g.skirmishPlays[3].style.memory ~= nil, true,
          "across stops: it remembers the tries the earlier stop lost")
end
test_a_skipped_band_keeps_its_tries_across_stops()

-- The rounds budget is for clearing a way: training skips at earlier stops do not spend
-- BLOCKED_ROUNDS (they used to, and the band was then "no band left" at every later stop)
local function test_training_skips_do_not_spend_the_blocked_rounds()
    local bands = { { node = 9, classId = 0x50 } }
    local g = stopGame({ "dead", "dead", "dead", "dead", "dead", "dead", "dead", "dead" }, GROWING,
        function(skirmish, g, story)
            if story < 4 then return skirmish(bands) end
            for _, l in ipairs(g.lines) do if l.blocked then return nil end end
            -- training skips the band at this stop too; the way's rounds still stand
            return skirmish(bands) or skirmish(bands, nil, { 9 })
        end, 5)
    Campaign.run(g.api)
    local last = g.lines[#g.lines]
    check(last and last.blocked, true, "rounds: the way's band is fought after three training skips")
    check(last and last.node, 9, "rounds: at its node")
end
test_training_skips_do_not_spend_the_blocked_rounds()

-- A band is its node and its class: another band arriving on the node starts on the first dice,
-- with no memory of the earlier one's tries
local function test_another_band_on_the_node_starts_fresh()
    local g = stopGame({ "dead", "dead", "won" }, GROWING, function(skirmish, g, story)
        if story == 1 then return skirmish({ { node = 9, classId = 0x50 } }) end
        for _, l in ipairs(g.lines) do if l.blocked then return nil end end
        return skirmish({ { node = 9, classId = 0x51 } }, nil, { 9 })
    end, 3)
    Campaign.run(g.api)
    check(g.skirmishPlays[3] and g.skirmishPlays[3].dice, Campaign.diceFor(1),
          "class: a different band is on the first try's dice")
    check(g.skirmishPlays[3] and g.skirmishPlays[3].style.memory, nil,
          "class: it remembers nothing of the other band")
end
test_another_band_on_the_node_starts_fresh()

-- A band dropped with tries played (its walk refused, or a chapter starting first) keeps the
-- tries and what they showed: the next fight of it is on later dice with its memory
local function test_a_dropped_band_keeps_its_tries()
    for _, how in ipairs({ "refused", "chapter" }) do
        local calls = 0
        local g = stopGame({ "dead", "won" }, GROWING, function(skirmish, g, story)
            if story == 1 then
                calls = calls + 1
                if calls == 1 then return skirmish({ { node = 9, classId = 0x50 } }) end
                -- the first try was lost; the walk back is refused, or the chapter starts
                if how == "refused" then return skirmish({}, "the lord does not move to node 9") end
                return nil
            end
            for _, l in ipairs(g.lines) do if l.blocked then return nil end end
            return skirmish({ { node = 9, classId = 0x50 } }, nil, { 9 })
        end, 3)
        Campaign.run(g.api)
        check(g.skirmishPlays[2] and g.skirmishPlays[2].dice, Campaign.diceFor(2),
              how .. ": the next fight is on the second try's dice")
        check(g.skirmishPlays[2] and g.skirmishPlays[2].style.memory ~= nil, true,
              how .. ": it remembers the lost try")
    end
end
test_a_dropped_band_keeps_its_tries()

-- A band's skipped mark holds until it is beaten: a clearing fight that wins removes it, so the
-- band is the first choice again (a stale mark would put the other band ahead of it)
local function test_a_win_clears_the_skipped_mark()
    local bands = { { node = 9, classId = 0x50 } }
    local phase, markedNil, again = 0, nil, nil
    local g = stopGame({ "dead", "dead", "won" }, GROWING, function(skirmish)
        if phase == 0 then
            local node = skirmish(bands)
            if node then return node end
            markedNil = true
            phase = 1
            return skirmish(bands, nil, { 9 })
        elseif phase == 1 then
            phase = 2
            again = skirmish({ { node = 9, classId = 0x50 }, { node = 7, classId = 0x51 } }, nil, { 9, 7 })
        end
    end)
    Campaign.run(g.api)
    check(markedNil, true, "mark: a skipped band is not offered to training")
    check(again, 9, "mark: after its win the band is the first choice again")
end
test_a_win_clears_the_skipped_mark()

-- A skirmish's wall (Bot.unarm): before it the escorts put their weapons in the convoy, all but
-- the strongest; the trainee keeps its own. Each goes back at the next prep screen (Bot.rearm),
-- and the line says what was put away. Run against a convoy the fake keeps.
local function test_a_skirmish_walls_its_escorts()
    local g = skirmishGame({ "won" }, GROWING, 3)
    local bags, _, counts = armBags(g)
    Campaign.run(g.api)
    local l = after(g, 1)[1]
    local deploy = {}
    for _, id in ipairs(l and l.units or {}) do deploy[id] = true end
    local put = {}
    for _, a in ipairs(l and l.escorts_unarmed or {}) do put[#put + 1] = a.unit end
    table.sort(put)
    -- fielded: the trainee 0x04 and escorts; the highest-level escort fielded keeps its arms
    local level, keeper = {}, nil
    for _, u in ipairs(roster()) do level[u.charId] = u.level end
    for id in pairs(deploy) do
        if id ~= 0x04 and (not keeper or level[id] > level[keeper]) then keeper = id end
    end
    local want = {}
    for id in pairs(deploy) do if id ~= 0x04 and id ~= keeper then want[#want + 1] = id end end
    table.sort(want)
    check(#want > 0, true, "wall: the skirmish fields an escort besides the strongest")
    check(table.concat(put, ","), table.concat(want, ","), "wall: every escort but the strongest is unarmed")
    -- the world map gives no convoy: each wall's weapons go back at the next prep screen (the
    -- next skirmish's or chapter's), all but the last skirmish's, with no prep after it
    local given = 0
    for _, x in ipairs(g.lines) do given = given + #(x.escorts_unarmed or {}) end
    local last = g.lines[#g.lines]
    check(counts.takes, given - #(last.escorts_unarmed or {}), "wall: each weapon goes back at the next prep")
    local pending = {}
    for _, a in ipairs(last.escorts_unarmed or {}) do pending[a.unit] = true end
    for _, id in ipairs(put) do
        if not pending[id] then
            check(#bags[id] >= 1, true, string.format("wall: 0x%02X holds a weapon again", id))
        end
    end
    -- the start record keeps what no prep has given back yet: chapter 2's start, the stop
    -- after chapter 1's last won skirmish's
    local stop1 = after(g, 1)
    local lastWon
    for _, x in ipairs(stop1) do if x.outcome == "won" then lastWon = x end end
    check(g.records and g.records[2] and #(g.records[2].unarmed or {}), #(lastWon.escorts_unarmed or {}),
          "wall: the start record keeps the weapons put away")
end
test_a_skirmish_walls_its_escorts()

-- A resumed start whose record says a wall put weapons away (arrive's `unarmed`): its prep
-- takes them back, with no memory of the skirmish
local function test_a_resumed_start_takes_the_wall_back()
    local g = fakeGame({ chapters = { { id = 1 } }, cap = 4, convoy = {} })
    local stored = { { id = 0x02, uses = 30, kind = "weapon", usable = true } }
    local took = {}
    g.api.convoy = function() return stored end
    g.api.take = function(a)
        took[#took + 1] = string.format("0x%02X 0x%X", a.unit, a.item)
        table.remove(stored, 1)
        return true
    end
    local arrive = g.api.arrive
    g.api.arrive = function(...)
        local at = arrive(...)
        if type(at) == "table" and at.chapter == 1 then
            at.unarmed = { { act = "give", unit = 0x02, item = 0x02, uses = 30, why = "wall" } }
        end
        return at
    end
    Campaign.run(g.api)
    check(took[1], "0x02 0x2", "resume: the prep takes the wall's weapon back")
end
test_a_resumed_start_takes_the_wall_back()

local function test_a_stop_trains_until_its_bound()

local function test_the_tower_comes_after_the_bands()

local function test_a_skirmish_retry_remembers_the_failed_tries()

local function test_a_skirmish_try_with_no_timeline_stops_the_campaign()
    -- a lost try botrun finished with no timeline would shrink the retry's memory unsaid: it
    -- stops the campaign with its reason, as a chapter's attempt does
    local g = skirmishGame({ "lost", "won" }, GROWING, 3)
    local play = g.api.play
    g.api.play = function(style, ...)
        local rec = play(style, ...)
        if style.skirmish then rec.timeline = nil end
        return rec
    end
    local ok, why = Campaign.run(g.api)
    check(ok, false, "skirmish timeline: a missing one stops the campaign")
    check(tostring(why):find("no timeline", 1, true) ~= nil, true, "skirmish timeline: and says why")
end
test_a_skirmish_try_with_no_timeline_stops_the_campaign()
    -- a try that lost a unit is reloaded; the retry's style carries that try's timeline, as a
    -- chapter's retry does, and the first try none
    local g = skirmishGame({ "lost", "won" }, GROWING, 3)
    Campaign.run(g.api)
    local p = g.skirmishPlays
    check(p[1].style.memory, nil, "skirmish memory: the first try has none")
    check(p[2].style.memory and #p[2].style.memory.attempts, 1, "skirmish memory: the retry has one")
    check(p[2].style.memory.attempts[1].try, 1, "skirmish memory: the failed try's timeline")
end
test_a_skirmish_retry_remembers_the_failed_tries()

local function test_a_skirmish_prep_buys_no_upgrade()
    -- every unit holds five Iron Swords and may use a Steel Sword: the upgrade's buy. A skirmish's
    -- prep buys none (the money is the next chapter's); the story's prep still does
    local iron = { id = 0x10, kind = "weapon", type = "sword", usable = true, uses = 40,
                   maxUses = 40, might = 5, hit = 90, crit = 0 }
    local stock = { { item = 0x11, price = { 450, 450, 450, 450 }, kind = "weapon", type = "sword",
                      maxUses = 40, might = 9, hit = 80, crit = 0 } }
    local g = skirmishGame({ "won" }, GROWING, 3, nil, { gold = 10000, stock = stock })
    local base = g.api.roster
    g.api.roster = function()
        local r = base()
        for _, u in ipairs(r) do
            u.canUse = { [0x11] = true }
            u.items = { iron, iron, iron, iron, iron }
        end
        return r
    end
    g.api.convoy = function() return {} end
    local by = { story = 0, skirmish = 0 }
    local buy = g.api.buy
    g.api.buy = function(p)
        by[g.phase] = by[g.phase] + 1
        return buy(p)
    end
    Campaign.run(g.api)
    check(by.skirmish, 0, "upgrade: a skirmish's prep buys none")
    check(by.story > 0, true, "upgrade: a story chapter's prep still buys")
end
test_a_skirmish_prep_buys_no_upgrade()
    -- arrive offers the band, then the Tower of Valni's node (harness arrive: last). The band
    -- fails both tries and is skipped; the stop goes on to the Tower, whose line says so
    local g = skirmishGame({ "lost", "lost", "won" }, GROWING, 3)
    g.offer = { { node = 9, classId = 0x50 }, { node = 0x1A, tower = true } }
    Campaign.run(g.api)
    local first = after(g, 1)
    check(first[1] and first[1].node, 9, "tower: the band is fought first")
    check(first[1] and first[1].outcome, "skipped", "tower: the band failed both tries")
    check(first[2] and first[2].node, 0x1A, "tower: then the Tower")
    check(first[2] and first[2].tower, true, "tower: its line names the Tower")
    check(first[2] and first[2].outcome, "won", "tower: the floor won")
    check(first[1] and first[1].tower, nil, "tower: a band's line does not")
end
test_the_tower_comes_after_the_bands()
    -- the trainee never catches up: SKIRMISHES_PER_STOP skirmishes, then the stop goes on
    local g = skirmishGame({}, GROWING, 0)
    Campaign.run(g.api)
    local first = after(g, 1)
    check(#first, Campaign.SKIRMISHES_PER_STOP, "skirmish: at most SKIRMISHES_PER_STOP a stop")
    check(first[#first] and first[#first].index, Campaign.SKIRMISHES_PER_STOP, "skirmish: numbered")
end
test_a_stop_trains_until_its_bound()

local function test_a_skirmish_that_loses_a_unit_is_reloaded()
    local g = skirmishGame({ "dead", "won" }, GROWING, 3)
    Campaign.run(g.api)
    local first = after(g, 1)
    check(#first, 1, "skirmish: one skirmish, two tries")
    check(g.restores, 1, "skirmish: the world map before the walk is loaded back")
    check(g.skirmishPlays[2] and g.skirmishPlays[2].dice, Campaign.DICE_STRIDE, "skirmish: the retry on other dice")
    local l = first[1] or {}
    check(l.outcome, "won", "skirmish: the retry won")
    check(l.reloads == 1 and l.deaths_reloaded == 1, true, "skirmish: the reload is counted")
    local s = skirmishGame({ "dead", "lost" }, GROWING, 3)
    Campaign.run(s.api)
    local sf = after(s, 1)
    check(sf[1] and sf[1].outcome, "skipped", "skirmish: skipped after SKIRMISH_TRIES")
    check(#sf[1].tries, Campaign.SKIRMISH_TRIES, "skirmish: at most SKIRMISH_TRIES tries")
    check(sf[1].tries[1].kills and sf[1].tries[1].kills["4"], 3, "skirmish: a reloaded try keeps its own kills")
    check(#sf, 1, "skirmish: its band skipped, no other band: the stop goes on")
end
test_a_skirmish_that_loses_a_unit_is_reloaded()

local function test_no_trainee_no_skirmish()
    local strong = { { charId = 0x01, level = 5, exp = 0, promoted = false, expLevel = 5, forced = true },
                     { charId = 0x03, level = 9, exp = 0, promoted = true, expLevel = 29 } }
    local g = skirmishGame({}, strong)
    Campaign.run(g.api)
    check(#g.skirmishPlays, 0, "skirmish: none without a trainee behind")
    check(#g.lines, 0, "skirmish: no line")
end
test_no_trainee_no_skirmish()

-- the escorts: forced first, then the strongest; no trainee, no non-fighter
check(table.concat(Campaign.escorts({
    { charId = 1, expLevel = 30, forced = false }, { charId = 2, expLevel = 8, forced = true },
    { charId = 3, expLevel = 12 }, { charId = 4, expLevel = 2 }, { charId = 5, expLevel = 11, fights = false },
    { charId = 6, expLevel = 10 } }, { [1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true },
    { 4 }, 9, 3, Bot.fights), ","), "2,1,3", "escorts: the forced lord, then the strongest")

-- A skirmish fields SKIRMISH_TRAINEES of the trainees behind, the stop's first, and credits
-- those alone: three behind field two, the third waits (seven weak units fielded at once lost
-- 57 of the 73 stops of the four Ch19-start campaigns)
local function test_a_skirmish_fields_two_trainees()

-- the weapons a skirmish's record counts: only the units it fielded (Campaign.weaponBags)
do
    local bags = Campaign.weaponBags({ { charId = 1, items = { { id = 20, uses = 3 } } },
                                       { charId = 2, items = { { id = 21, uses = 4 } } } }, { 1 })
    check(bags[1] and bags[1][1].id, 20, "weaponBags: a fielded unit's weapons")
    check(bags[2], nil, "weaponBags: a benched unit's are not counted")
end
    local many = {
        { charId = 0x01, level = 9, exp = 0, promoted = false, expLevel = 9, forced = true },
        { charId = 0x02, level = 1, exp = 0, promoted = false, expLevel = 1 },
        { charId = 0x03, level = 9, exp = 0, promoted = false, expLevel = 9 },
        { charId = 0x04, level = 1, exp = 0, promoted = false, expLevel = 1 },
        { charId = 0x05, level = 2, exp = 0, promoted = false, expLevel = 2 },
        { charId = 0x06, level = 9, exp = 0, promoted = false, expLevel = 9 },
        { charId = 0x07, level = 9, exp = 0, promoted = false, expLevel = 9 },
        { charId = 0x08, level = 9, exp = 0, promoted = false, expLevel = 9 },
    }
    -- chapter 1 fields all eight: the carried curve is 9, and 0x02, 0x04, 0x05 are behind
    local g = skirmishGame({ "won" }, many, 0, 8)
    g.api.roster = function()
        local r = {}
        for i, u in ipairs(many) do
            r[i] = { id = i, charId = u.charId, classId = u.charId == 0x01 and 2 or 0x26,
                     level = u.level, expLevel = u.expLevel, exp = 0, promoted = false,
                     forced = u.forced, canUse = {}, items = {} }
        end
        return r
    end
    Campaign.run(g.api)
    local p = g.skirmishPlays[1]
    local l = after(g, 1)[1] or {}
    check(#(l.behind or {}), 3, "skirmish: three trainees behind")
    check(p and #p.style.trainees.ids, Campaign.SKIRMISH_TRAINEES, "skirmish: two of them trained and credited")
    local fielded = {}
    for _, u in ipairs(p and p.pick and p.pick.units or {}) do
        if u.why ~= "benched" then fielded[#fielded + 1] = u.charId end
    end
    table.sort(fielded)
    local want = { table.unpack(p and p.style.trainees.ids or {}) }
    for _, id in ipairs({ 0x01, 0x03, 0x06 }) do want[#want + 1] = id end
    table.sort(want)
    check(table.concat(fielded, ","), table.concat(want, ","),
          "skirmish: the two trainees and the three strongest escorts, the lord among them")
    check(table.concat(l.training or {}, ","), table.concat(p and p.style.trainees.ids or {}, ","),
          "skirmish: its line says who it trained")
end
test_a_skirmish_fields_two_trainees()

print(string.format("%s -- %d assertions", fails == 0 and "ok" or (fails .. " FAILED"), tests))
os.exit(fails == 0 and 0 or 1)
