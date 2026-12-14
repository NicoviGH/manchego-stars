#!/usr/bin/env python3
"""Repo drift guard. ONE source of check logic, run by CI, the git pre-commit hook,
and `make check`. Keeps doc/plan drift from landing.

Catches (CHECKS is the authoritative list -- one check_* per gate): compile/parse
gates (Python tooling, unit tests, campaign YAML), doc/comment drift (dangling
tools/docs references, resurrected "dead concepts" -- abandoned tool names, dead
symbols, retired implementation phrases -- everywhere except decisions.md, the ADR
log that is *supposed* to record what we dropped, and test_* fixtures), generated
indexes freshness, chapter status/deployment schema, injection order, the
engine-hook guards, the engine/content boundary, save-layout stability, and
advisory lane ownership.

What it does NOT catch: arbitrary prose that contradicts the code without using a
known-dead term. The defense there is single source of truth (link, don't restate)
and the Definition of Done -- see docs/decisions.md Working Conventions.

Exit 0 = clean, 1 = drift found. Run from the repo root.
"""

import ast
import functools
import glob
import os
import re
import shutil
import subprocess
import sys
import tempfile
import traceback

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def _read_text(path):
    """A file's text, closed behind it (a bare `open().read()` leaks the handle until GC)."""
    with open(path, encoding='utf-8') as fh:
        return fh.read()


def _injector():
    """`inject.source` -- the injector's SOURCE, every file of it, not just build_campaign.py.

    #389 moves code out of build_campaign.py into tools/inject/. A guard that kept opening the
    old path would not fail when its target moved; it would go quiet. Stdlib-only, so the lean
    `checks` CI job can import it."""
    tools = os.path.join(REPO, 'tools')
    if tools not in sys.path:
        sys.path.insert(0, tools)
    from inject import source
    return source

# Docs that carry prose facts (decisions.md is handled specially per-check).
# Every doc a HUMAN OR AGENT FOLLOWS, not just the ones under docs/. `.github/` and
# `.claude/skills/` were unscanned until 2026-08-26 and both had already drifted:
# `custom_unit.md` still said `clone_into` (dead since #65) and the dialogue-pass skill
# still taught the 29/42-CHARACTER wrap that #298 replaced with pixel budgets. A doc that
# instructs is exactly the kind this guard exists for.
DOC_GLOBS = ['docs/**/*.md', 'AGENTS.md', 'CLAUDE.md', 'README.md', 'HANDOFF.md',
             '.github/**/*.md', '.claude/skills/**/*.md',
             # campaign.yaml is a DECLARATION the build reads, and its comments are doctrine
             # like any docstring's -- it opens by telling the reader which tool consumes it.
             # It went unscanned until #30, and what it named there was `build-campaign.ts`:
             # a tool that NEVER EXISTED, planned in the PRD's Node toolchain and dropped by
             # ADR 0004 before a line of it was written. Its name is in the dead registry for
             # that reason, alongside the `data_sources:` block's two more, whose files were
             # never committed either.
             # The CHAPTER yaml joined in #393, once the eight live hits of the retired
             # 29/42-CHARACTER wrap vocabulary it was carrying were read in context and
             # cleared. It holds more authored prose than any doc in this repo -- dialogue
             # rationale, wiring notes, the locked-beat record -- and every line of it is
             # doctrine the next session reads.
             'campaigns/*/campaign.yaml', 'campaigns/*/chapters/*.yaml',
             # #588's review found the rest of the authored campaign prose unscanned -- the
             # lore files, the unit files, the onboarding catalog and opening montage -- and
             # the playtest matrix's notes: each had live "ours" lines while the gate was green.
             'campaigns/*/*.yaml', 'campaigns/*/events/*.yaml', 'campaigns/*/pcs/*.yaml',
             'campaigns/*/npcs/*.yaml', 'campaigns/*/lore/*.md', 'campaigns/*/maps/README.md',
             'tools/playtest/matrix.yaml', 'CREDITS.md']

# Terms that are NEVER legitimate in vision/ops docs OR hand-written code comments:
# abandoned tools, dead code symbols, retired implementation phrases. decisions.md
# and this file are EXEMPT (the ADR log records what we dropped; this list names it).
# Context-dependent terms (Event Assembler / devkitARM / "damage-type") are
# intentionally NOT here -- they appear legitimately in negation ("no Event
# Assembler").
#
# REGISTRY DISCIPLINE (decisions.md 2026-07-02 "Comments are testimony"): when a
# change RETIRES a mechanism or term, add its key phrases here in the same commit.
# The 2026-07-02 stale-comment incident ("zeroed personal growths" surviving in a
# build_campaign.py header long after donor-parity replaced it, then leaking into
# an ADR) happened because this scan covered docs only and the growth patterns were
# too narrow to match the comment's phrasing -- both fixed below.
DEAD_CONCEPTS = [
    # retired by ADR 0529 (#764): the fog read no longer stands the strongest enemy seen so far
    # at the nearest unseen tile within a fixed reach; it prices each unseen red the chapter
    # placed or brought on, by the chance it is in its own reach, inside each unit's death
    r'\bFOG_REACH\b', r'\bstrongest enemy seen so far\b', r"\bfrom the fog's edge\b",
    # retired by ADR 0523 (#764): a job's way reads each stop at the enemy phase it is stood on
    # (the coming phase: every red; a later one: the reds that hold their tile), not every stop
    # against the reds where they stand now. The exact retired line of routeLoss's comment, and
    # legLive's, as on main at a9775797
    r'\bthe enemies stand\s+(?:--\s+)?where they stand now\b',
    r"\beach stop's\s+(?:--\s+)?strikes as routeLoss reads them\b",
    # retired by ADR 0525 (#764): the judged phases stand a chapter's scripted arrivals in, and a
    # wave due before the phase after triggers the lookahead (ADR 0389's dropped trigger is back)
    r'\bno arrival is placed\b',
    r'\bNo arrival trigger: the second phase\b',
    # retired by ADR 0521 (#764): a dated goal's chance (and so its forfeit) leaves out a taker the
    # jobs refuse (Goals.list's `refused`); ADR 0520's "still counts" no longer holds
    r'\bforfeit read still counts a taker whose job\b',
    # retired by ADR 0520 (#764): a known closer forces the lead only when the take in its reach
    # is over the taker's death cap, not on any damage its strike deals; and over the cap the
    # least excess no longer comes straight after the stall rule (forfeits rank within a cap).
    # Each the exact retired line (ADR 0519's text in goals.lua 416 and 820, ADR 0384's in
    # planner.lua 37, as on main at 9cae1b91), so true later text is not caught
    r'\bany damage is a threat\b',
    r"\(Bot's: whether the closer strikes a taker on the tile, M\.leads\)",
    r'\bleads that red when the red would strike the taker on it\b',
    r'\bthe game is played, then the least over the cap, and it is labelled\b',
    # retired by ADR 0514 (#764): a skirmish's escorts are the strongest, not the least above
    # the curve
    r'\bleast (far )?above the curve\b',
    # retired by ADR 0517 (#764): admission has two stages (the wear read, then the next phase
    # alone), and the wear ranks nowhere; ADR 0515's wording ("admission reads the next phase
    # alone", "the wear only ranks", the wear a tie-breaker among the admitted) is false now
    r'\bthe wear only ranks\b',
    r'\bwear\b.{0,40}\b(?:ranks?|tie-?break\w*)\b.{0,40}\badmitted\b',
    r'\badmission reads the next (?:enemy )?phase alone\b',
    # retired by ADR 0513 (#711): the prep shop sells a money item for a wanted plan the purse
    # cannot pay (Bot.sales), so the record's `sold` is no longer always empty
    r'\(none: nothing is sold\)',
    # retired by ADR 0498's 2026-12-10 amendment (#764): the decision side never reads a looter's
    # US_DROP_ITEM flag (a player cannot see it); the flag stays the referee's (record, drop watch)
    r'\bGoals\.looters\b[^\n]*\bUS_DROP_ITEM\b', r'\bUS_DROP_ITEM\b[^\n]*\bGoals\.looters\b',
    # retired by ADR 0495 (#743): the wear asks whether the turn between heals a unit back
    # (healsFor), not whether any heal reaches it (carries)
    r'\bcarries\(id\)', r'\bunhealed\[', r"no heal of the army's (can )?reach",
    # retired by ADR 0492 (#764): the plan without the win is kind "nowin", for any win act; the
    # bare word stays the harness's own (the action menu offered no Seize: harness.lua, botrun)
    r'\bkind\s*=\s*"noseize"', r'"noseize"\)', r'\|"noseize"\|',
    # retired by ADR 0490 (#754): a unit's own heals are read one per item kind (sight.mends,
    # Bot.mendsAt, ownHeals), not the first in the bag
    r'\bsight\.mend\b', r'\bs\.mend\b', r'\bmendAt\b', r'\bownHeal\b',
    # retired by ADR 0475 (#730): Goals.forfeited reads `owed` (every owed recruit whose death is
    # not the win), not the loose recruits alone
    r'\bcloses\.loose\b',
    # retired by ADR 0474 (#742): a cell is judged on tries to a clean clear, on the share of
    # pairs where each arm needed more; the attempt-1 death endpoint's vanilla bar and the
    # pilot's paired-or-marginal choice are gone
    r'\bVANILLA_DEATH_MAX\b', r'\bvanilla_deaths\b', r'--analysis\b', r'\bmarginal analysis\b',
    # retired by ADR 0473 (#766): the Talk job is worth its best meeting (Goals.meetings), not
    # its first
    r'\bGoals\.meeting\b',
    # retired by ADR 0468 (#766): a talk's script is read for its price (sight.talkPrice), not
    # only whether it reaches the paid script; the event walk has no memo (every visitor keeps
    # state through CALLs)
    r'\bcallsScript\b', r'\{ memo = true \}',
    # retired by ADR 0467 (#765): a retry's memory is the failed attempts' timelines
    # (timeline.lua), not four hand-picked lists; the hold reads Timeline.holdTurns
    r'\bstyle\.arrivals\b', r'\bmemory\.(?:enemies|arrivals|closings|fates)\b',
    r'\brememberLosses\b', r'\bkeepOne\b',
    # retired by ADR 0464 (#741): the guide's reinforcements claims are not played; the hold
    # reads only a retry's remembered arrival turns
    r'\breinforcements claim cites\b', r"\bwhere a reinforcements claim's turns go\b",
    r'\bclaim now resolves to the waves\b',
    # retired by ADR 0463 (#743): a struck unit in the judged enemy phase keeps its likeliest HP,
    # never its expected damage off (the mean)
    r'\btakes its expected damage off the target\b', r'\bas a strike takes its expected damage\b',
    # retired by ADR 0454 (#717): an enemy-phase death is graded by the plan the phase met, not
    # by the plan that moved its unit; the calibration table's mover-first columns are gone
    r'\bgraded by the plan that (last )?moved\b', r'\bmoved under, over by the phase end\b',
    r"\bdeath's grader \(record\)",
    # retired by #664 (ADR 0409's amendment): the scout lap no longer carries on at the first
    # win; a chapter gets every attempt for a clean clear, then the best win is carried on from
    r'\bSCOUT_PATIENCE\b',
    # retired by ADR 0429 (#667): a kept failing run is a campaign's ~160 MB dir and its log,
    # not a single chapter's 15 MB; a worker log's end is its read-only mark, not its age
    r'~15 MB of logs each', r'\bLIVE_S\b', r'\brun_playing\b',
    # retired by ADR 0427 (#655): a wall costs its fall to the strikers at it, not the walk; any
    # unit that can hurt it is offered the strike; a wall strike earns no flat `breach`
    r'\bbreach: a way opened\b', r"\bcut-off unit's strike on its breach\b",
    r'\bthe obstacles u walks to on its own costs\b',
    # retired by #639 Part B: GetUnitKillExpBonus's other branch (chapterModeIndex != 1) is
    # reachable now that the vanilla route walk plays Ch9 onward; mode 1 is only the common route
    r'\bthe only branch our campaign can reach\b', r'\bmode 1 is our whole\s+campaign\b',
    # retired by PR #645's review (ADR 0423's 2026-11-18 note, ADR 0424): #642's price reads
    # the uses the game's played ways spend (sight's `wear`); the blows x hit count is gone
    r'\battackOf\.uses\b', r'\battackOf`\s*\.uses\b',
    # retired by ADR 0418 (#510, lap3p's Ch13 crash): a booster is what the game's Use routes to
    # CanUnitUseStatGainItem (INSPECT.BAG.USE), no longer any item with a stat-bonus pointer
    r'\bK\.ITEM_STAT_BONUSES\b', r'\ban item with stat bonuses\b',
    # retired by ADR 0413's amendment (2026-11-14, party1's Ch10 crash): a take rebuilds the
    # convoy as the Supply screen does (ClearSupplyItems, AddItemToConvoy for each item left);
    # RemoveItemFromConvoy has no caller in the game and its pack copies the scratch buffer in
    r'\bSYM\.RemoveItemFromConvoy\b',
    # retired by ADR 0413 (#510, the party plan's PR 2): a seal is one of the acts Bot.uses
    # plans (from the bag or the convoy) and api.use spends; the convoy is read to its first
    # empty slot, never by gConvoyItemCount (set only while its chooser is open)
    r'\bBot\.promote(?:Order)?\b', r'\bapi\.promote\b', r'\bgConvoyItemCount of them\b',
    # retired by #510 PR A (ADR 0400): the flat fog penalty in the judged score gave way to one
    # strike from the strongest enemy seen, from the fog's edge, as a tie-breaker; the versions
    # refuted on the way (that strike inside the chance to die, the sturdy units leading into
    # the fog) and step 3's always-judged step back are retired with it
    r'\bW\.fog\b', r'\bfog risk for a fragile unit\b',
    r'\bfog counts in the chance to die\b', r'\bsturdy lead\b', r'\bfragile follow\b',
    r'\bstep back is always judged\b',
    # retired by ADR 0399 (#510, Nicolas 2026-11-10): a retry remembers every enemy earlier
    # attempts showed, not only arrival turns; and a chapter start stops at the retry cap
    # (styles drawn again), never once every style has been tried
    r'\bremembers only the (?:reinforcement )?arrival', r'\bremembers one thing\b',
    r'\bno tile, unit or outcome\b', r'\bno clean clear in all \d+ styles\b',
    # retired by ADR 0449 (#713): an arrival is kept by character, class and arrival turn, so
    # "by slot, character and class" alone is stale for a remembered enemy; the start unit's own
    # wording says "a unit on the field at the start by slot"
    r'\bby slot, character and class \(Board\.memoryKey\)', r'\bso a unit keeps its slot;',
    # retired by ADR 0388's 2026-11-11 amendment (#510, run fwd1): a missed reward no plan was
    # offered is `never_offered`; the record never knew whether a unit could reach it
    r'\bskipped from unreachable\b', r'`unreachable` \(never offered\)',
    r'\bunreached = "unreachable"',
    # retired by ADR 0403 (#510 fwd1 item C): a board that cannot change any more is no longer
    # the only "no progress" rule; sixteen player phases without progress end an attempt too
    r'\bis the only "no progress" rule\b',
    # retired by ADR 0404 (#510 fwd1 call 1): a retry gets its own dice, so a style played again
    # is a new try, and a chapter stops at the attempts cap, not when every style was played
    r'\bnever re-seeded\b', r'\bplayed with what it remembers\b', r'\breplays that try\b',
    r'\bnever spent again\b',
    # retired by ADR 0397 (#510): a key an enemy drops is a way to a chest or through a door,
    # so a door is no longer a breach only for a unit already holding a key
    r'\bwhich no rule here spends\b',
    # retired by ADR 0385's 2026-11-09 amendment (Nicolas): there are no human playtests;
    # vanilla is the playtesters' proxy, so no result is gated on coded human sessions
    r'\bUNVALIDATED_HUMAN\b', r'\bhuman calibration\b', r'\bmontecarlo\.py human\b',
    r'\bhuman --form\b', r'\bblind friend\b', r'\bfour calibration maps\b',
    r'\bas the humans found\b', r'references/sim/human\b', r'--human-dir\b',
    # retired by the same day's second amendment: no evidence orders vanilla's chapters by unit
    # losses, so the canary (Ch1 below Ch5, Ch2 below Ch6) and its banner are gone
    r'\bCANARY INVERSION\b', r'\bCh1 below (?:vanilla )?Ch5\b', r'\bCh2 below (?:vanilla )?Ch6\b',
    # retired by #510 T107a (ADR 0395, amended): a tuning-seed death the frozen run did not
    # have is said and never blocks promotion, explained or not
    r'\bunexplained (new )?death(s)? blocks?\b', r'\bnew unexplained death or stall\b',
    r'\bwitnessed new death is said and does not block\b',
    # retired by #510 T100e (ADR 0385): a chapter cell plays K pinned campaigns an arm, named by
    # `--chapter N`; it no longer takes one suite start an arm
    r'--ours-start\b', r'--vanilla-start\b', r'\btwo pinned starts\b',
    # retired by #510 T100c: an enemy act is one gProcScr_CpPerform (harness.lua
    # watchEnemyActs), never a change of gActionData's subjectIndex, which a phase start's heal
    # and status displays also write
    r'\bsubjectIndex\b[^.\n]{0,20}\bchang(?:e[sd]?|ing)\b[^.\n]{0,40}\bacts?\b',
    r'\bacts?\b[^.\n]{0,60}\bwhen(?:ever)?\b[^\n]{0,30}\bsubjectIndex\b[^.\n]{0,10}\bchang',
    r'\bacts?\b[^.\n]{0,20}\bkeyed\s+on\b[^\n]{0,20}\bsubjectIndex\b',
    # retired by #510 step 9 PR-H (ADR 0385, built): the verdict is exact Clopper-Pearson bounds on
    # any protected death at every look; exact McNemar, the Haybittle-Peto early bar and the
    # score intervals it reported with are gone, and a cell no longer counts clean clears
    r'\bmcnemar_exact\b', r'\bEARLY_P\b', r'\bFINAL_P\b', r'\bnewcombe_paired\b',
    r'\bsquare_and_add\b', r'\bHaybittle[-\u2013 ]Peto\b',
    # retired by #510 step 9 PR-G (ADR 0395): the suite's held-out seeds play under `--held-out`
    # (counts only, with the promotion result) or `--freeze`; `--baseline` is gone
    r'\bsuite --baseline\b',
    # retired by ADR 0384's 2026-11-03 amendment (#566): SC-003's stand-in baseline is PR-D's
    # AiDecideMain calls, never PR-A's CPU
    r'\bwithin 20% of PR-A\b', r"\b(?:within|inside) SC-003's 20%",
    # retired by ADR 0384's panel amendment (2026-11-02, research record 0024): among admitted
    # plans the progress comes before the judged score; the score only breaks a progress tie.
    # Matched a line at a time, as every pattern here: a phrase wrapped across lines escapes
    r'\bscore\s+(?:comes\s+)?(?:before|ahead\s+of)\s+(?:the\s+)?progress(?:es|ing)?\b',
    r'\bvalue\s+(?:before|ahead\s+of)\s+(?:the\s+)?progress(?:es|ing)?\b', r'\bchip\s+a\s+step\s+back\s+beats\b',
    # retired by ADR 0384's amendment (Nicolas, 2026-11-01): over the cap, a game over comes
    # before the excess; a lord's death is never one more risk among the protected
    r'does not\s+weigh a game-over', r'\bthe least over it is\s+played\b',
    # retired by #510 step 9 PR-C (ADR 0384): the judge branches every uncertain kill up to
    # BRANCH (8) and counts the rest, and the call returns the phases it judged
    r"BRANCH most uncertain kills", r'\bplan\.phases\b',
    # retired by #510 step 9 (ADR 0388): a board seen again is a `board_repeats` count; a stall
    # is FR-007's (`stall_events`: an unjustified seize skip, or three idle player phases)
    r'\brec\.stalls\b', r"record's `stalls`",
    # retired by ADR 0384 (2026-11-01), which says what it changes in 0381-0383: a green unit's
    # death is a game over (escort) or a forfeit (recruit) or a tie-break, never priced as a
    # player unit's; no planner decision reads the clean clear; worth x chance only orders the
    # beam's candidates. Each is held on the retired OBJECT ("as one of ours", "what the clean
    # clear counts", "between plans"), so the current prices ("priced as the chapter") pass, and
    # a gap holding "no longer"/"never"/"not"/"only" is the retirement itself, not the claim
    r"\bgreen\b(?:(?!\b(?:no longer|never|not)\b)[^.\n]){0,30}\b(?:priced|paid)\s+as\s+"
    r"(?:one of ours|ours|a player unit)",
    r"\b(?:pays?|paid|paying|prices?|priced|pricing)\s+(?:an?\s+|the\s+)?green\b[^.\n]{0,25}"
    r"\bdeaths?\s+as\s+(?:one of ours|ours|a player unit)",
    r"\bplanners?\b(?:(?!\b(?:no longer|never|not)\b)[^.\n]){0,20}\b(?:pays?|paid|paying|prices?"
    r"|priced|pricing)\s+what the clean clear counts\b",
    r"\bworth\s*(?:x|\*|×)\s*(?:the\s+)?chance\b(?:(?!\b(?:no longer|never|not|only)\b)"
    r"[^.\n]){0,20}\b(?:decides?|decided|deciding|picks?|picked|chooses?|chose)\s+"
    r"(?:between|among|which)\b",
    # retired by #510 step 9's goal worth (ADR 0383): the planner weighs what is still left to
    # get (goals.lua), never a flat step of ground or a recruit's fixed credit
    r'\bW\.progress\b', r'\bW\.recruit\b', r'\ba\.progress\b',
    # retired by ADR 0382's 2026-10-30 amendment: a claimed recruit's talker keeps its whole
    # menu (the recruit's goal worth pulls it), never a duty cut to the march on it
    r'\btalkDuty\b', r'\bclaim(?:ed recruit)? is played first\b',
    # retired by #510 step 9 (ADR 0377): an exchange's odds are the game's own play of it,
    # every roll caught (sight.lua `played`), never a blow model of displayed hit and x3 crits
    r'\bhitChance\b', r'\bCRIT_MULTIPLIER\b', r'Planner\.blows\b', r'plan\.branch\b',
    # retired by #510 step 9 design part A: a clear counts when the record's `clean` holds
    # (won, no blue or green unit lost, every owed recruit joined, every reward taken)
    r'\ball_alive\b',
    # retired by #510 step 9: one choice-menu picker answers ch01's lead menu and vanilla's
    # route split (INSPECT.pickMenuRow)
    r'INSPECT\.pickLead\b',
    # retired by #510 step 9 PR E: the team is Bot.team's pick over the map's demands, never a
    # level-ordered fill or a shuffled deploy, and the route is a campaign setting, never drawn
    r'Bot\.prep\b', r'STYLES\.route', r'\broute 50/50\b',
    # retired by #510 step 9's re-derivation audit (ADR 0377, amended 2026-10-29): a key is the
    # game's GetUnitKeyItemSlotForTerrain, a won-back chest its BATTLE_HandleItemDrop, owed
    # recruits its talk table -- never a copied id list, a seen-blue set or a decomp regex
    r'INSPECT\.BAG\.KEYS\b', r'\bblueSeen\b', r'explore\.downed\b', r'cfg\.recruits\b',
    # (audit 10): an enemy in fog is the game's own US_BIT9 (board.lua `fogged`), never a copy
    # of bmtarget.c's fog test
    r'sight\.visible\b', r'\bs\.visible\b',
    # retired by #510 step 9 PR D (ADR 0369): who may Seize and a unit's reach are the game's
    # answers (CanUnitSeize, GetUnitEquippedWeapon) read through sight.lua, never board.lua's
    # copies; the enemy's strike is the AI's own decision (AiDecideMain since audit 13), not a
    # copy of its slot loop
    r'Board\.canSeize', r'Board\.lordPid', r'Board\.attackRange', r'LORDSEL_FLAG_BASE \+ i\) to know',
    r'\bruledOut memo\b', r'\baiPick\b', r'\btakenCandidates\b', r'\bdiesWorst\b',
    r'sight\.forecast\b',
    # retired by #510 step 9 PR C (ADR 0368): the greedy clear-bot core moved whole into bot.lua
    # (aggression "greedy"); harness.lua binds it as BOT
    r'\bclearbot\b', r'test_clearbot',
    # retired by #531's raid PR: the raids are declared cases (`idle`/`raided`), ch05.lua's
    # reliquaries read CAMPAIGN.VILLAGES, and the flag parser is inject.decomp.flag_number
    r'scenarios\.ch0[25]raid\b', r'reliquaries are keyed by .name.', r'\b_flag_number\b',
    # retired by #531: the harness's remaining local slots are MEASURED (check_lua_local_headroom),
    # never written down; "2 slots left" / "198 locals" went stale everywhere it was copied.
    # Bounded to the retired CLAIMS: the scan is case-insensitive, so `\b` keeps "12 slots
    # left" out, and the ceiling patterns name the harness sitting AT/AGAINST/NEAR the
    # 200-local ceiling -- a bare "at that ceiling" is ordinary English (test_check_comment_drift).
    r'\b2 slots left\b', r'\b2 free slots\b', r'\b198 top-level locals\b',
    r"(?-i:\bAT (?:that|Lua's) ceiling)", r'\bsitting at that ceiling\b',
    r"\b(?:at|against|near) (?:Lua's |the |a )?200-local ceiling",
    r'\btwo remaining slots\b', r'\btwo top-level\s+local slots left\b', r'\bone of the (?:last|two) (?:free|remaining) slots\b',
    # retired by #531 G3: the verdict cache keys on a row's `entry`, so a chapter case binds a
    # generic function with `lua:` and no wrapper "delegates" to keep the cache attributing it
    r'\bdelegates rather than alias', r'\bdelegate, don.t alias',
    # retired by #538 (ADR 0367): the battle-anim recorders' knobs and tables left with them; a
    # line restoring one cites the ADR (DEAD_CONCEPT_CITATIONS)
    r'\bPT_CHAR\b', r'\bPT_ROUNDS\b', r'\bPLAYTEST_CHAR\b', r'\bPLAYTEST_ROUNDS\b',
    r'\bRESKIN_CLASS\b', r'check_recordenemy_knows_every_raw_pid',
    # retired by ADR 0363, edited in place (Nicolas, 2026-10-23): a planned chapter gets no
    # difficulty reading, so there is no projected target, its twin's or the yardstick's
    r'unwritten_projection', r'planned_target', r'vanilla_projection',
    # retired by #510 step 7 (ADR 0364): threat is the heaviest engagement, not every enemy
    # at once on turn 1
    r'all-turn-1 bar', r'as if every enemy attacked on turn 1',
    # retired by #510 step 7 prep: one force walk (difficulty.chapter_force), and the twin's
    # Body list lives in danger_map
    r'chapter_enemy_bodies', r'timeline\.vanilla_bodies', r'tl\.vanilla_bodies',
    # retired by ADR 0361: class tags are read from the decomp (difficulty.class_tags)
    r'CLASS_TAGS(\.get|\[| = \{)',
    # retired by ADR 0360: tomes carry their FE8 type (anima/light/dark); test with fc.is_magic
    r"\.kind\s*(==|!=|in)\s*\(?\s*['\"]magic['\"]",
    # retired by #510 step 5: the team is fielded per career (difficulty._fielded)
    r'_best_field',
    # retired by #510 step 4: the parity read rolls every enemy per career (enemy_careers)
    r'mean-value model', r'mean-value proxy',
    # retired by #490: the guard covers every rewritten raw-pid row, not only name plates
    r'assert_named_raw_pids_are_exclusive',
    # retired by #508: no two chapters share a pid the build writes a line into
    r"grell and ch04's mogall share",
    # retired by #495: ch06's dropper carries a Horseslayer (shark-rider-horseslayer), and the
    # chapter-chunk pin is the generic check_chapter_lua_facts
    r'shark-rider-halberd', r'check_ch06_lua_matches_yaml',
    # retired by #493: a cast member grows on its stat donor's curve (inject.stats.cast_growths)
    r'growth_rates',
    # retired by #493: a chapter names its vanilla map donor once, as `map.vanilla_layout`
    r'base_layout',
    # retired by #493: in-map shops are the map donor's, inherited (villages.chapter_shops)
    r'elven_store', r'CH05_SHOPS',
    # retired by #486: a unit's class is a vanilla token resolved like an enemy's, no display map
    r'CLASS_MAP',
    # retired by #486: a cast member's kit lives in its unit file's inventory, read by unit_items
    r'CLASS_LOADOUT',
    # retired by #459: the roster keeps vanilla's recruit cadence, not a fixed pool (ADR 0342)
    r'16–18 (?:pool|roster|units)',
    # retired by #479: a wave lands by `arrives_turn` inside `enemy_units`, the one spelling
    r'trigger_turn', r'spawn_turn', r'enemy_reinforcements', r'ARRIVAL_TURN_FIELDS',
    # retired 2026-10-10: gold comes from in-map sources only, never a clear stipend (ADR 0092)
    r'gold_reward',
    # retired by #430: rescue_forecast asks danger_map's calibrated model (ADR 0312)
    r'sink_band', r'concurrent_attacker_cap', r'arrival_to_cells',
    # retired by #430: the vanilla party is derived along the chain, not curated per twin
    r'PARITY_REFERENCE_ALLY_UDEFS', r'vanilla_allies\(',
    # retired by #412: the chapter frame points the roster and reads list symbols from the group
    r'assert_event_group_roster', r'CH0\d_EVENT_LISTS',
    # retired by #411: an appended message is reserved by the allocator, never by its writer
    r'set_message_body\([^)]*create=', r'neighbourhood sweep',
    r'build-campaign\.ts', r'build-events\.ts', r'pull-srd', r'map-class\.ts',
    # retired by #491: one item table (inject.decomp.ITEM_ENUM), one art registry (inject.unit_art)
    r'WEAPON_ITEM_ENUM', r'CH0\d_ITEM_IDS', r'VANILLA_ONLY_ITEM_TO_WEAPON', r'_GUEST_CONSUMABLES',
    r'srd-snapshot', r'open5e-snapshot', r'CLASS_WEAPON', r'WPN_EXP_E',
    r'zeroed.{0,24}growths?', r'flat-?E rank', r'pure[- ]class (?:growth|rate)',
    r'gen-chapter-index\.rb', r'gen-class-index\.rb',  # ported to Python 2026-06-09
    # retired by the 2026-07-02 comment sweep:
    r'clone_into',                     # #65 clone-class approach -> per-character _u25
    # retired by #311 (2026-08-23): the wrapper DOES page a turn at two lines and each page is
    # its own [A], so a press count is a fact about the WRAP, read off the rendered body. The
    # false claim had been written down THREE times -- #311's own scope, a decisions.md
    # postscript, and HANDOFF's #298 entry, which survived the correction because nothing
    # scanned for it. Registering it is what the ADR log calls registry discipline.
    r'presses? ==\s*authored boxes', r'wrapper never invents a page break',
    # retired by #347: a reskin CLONES a vanilla class into its own slot, so `base` is
    # many-to-one -- four bases are claimed twice, and a base-keyed dict silently handed
    # ch01's Fire Imps to ch05's skeletons for twelve days. A skin is resolved by its SLOT.
    r'reskin_by_base',
    r'tileset_stem\s*=',               # _register_chapter_map reads the layout's stamp
    r'BATTLE_FOLLOWUP_THRESHOLD',      # misnomer; real: BATTLE_FOLLOWUP_SPEED_THRESHOLD
    # Marty's "spore covenant" (2026-07-29): a ch05 villain-foil thread we drifted away
    # from while writing the chapter and never actually used in a beat. Retired so it
    # can't creep back into his character. Marty's voice is lore/marty.md Voice, full stop.
    r'spore covenant', r'composter vs\.? the taxidermist',
    r'two necromancers, opposite covenants',
    # retired by #203 (2026-08-01): ch04's parley converts the wolf pack IN PLACE -- one
    # CHECK_ALIVE-guarded CUSN per wolf -- so there is no clear-and-reload to describe, and
    # the green allies are Mauthe Doogs in the NPC palette, not a Lycanroc table.
    r'pack table[- ]swaps?', r'table[- ]swaps? the (?:\d+ |five )?generic',
    r'green Lycanroc (?:NPC )?(?:pack|all(?:y|ies))',
    # retired by #220 (2026-08-03): common playtest mechanics are state-driven.
    r'bootToMap.{0,40}alternat(?:e|es|ing).{0,12}(?:A.{0,3}START|START.{0,3}A)',
    r'chooseAttack.{0,50}row 0 blind',
    # retired by #238 (2026-08-06): the base-tiles grid comes from SYM like every other
    # symbol. The literal it held drifted and made ch03's doors and chests read as broken.
    r'GBMMAPBASETILES_ADDR',
    # retired by #25 (2026-08-14): Sahnar is no longer a turn-2 riser. Ravisin raises her ON
    # SCREEN in scene 3 and she guards the arena from turn 1, which is vanilla's own shape
    # (UnitDef_088B5914 LOAD1s Joshua there right after the prep CALL). Two things go with it:
    # the quake no longer cracks her sarcophagus, and scene 6 is a plain on-map bubble --
    # the "one place the twin fails us" note was only ever true while she was absent from the
    # field, and a later pass must not build it the backdrop that note asked for.
    # retired by the pixel wrap (2026-08-21): `_wrap_fe_lines` takes a PIXEL budget, and the
    # 29/42/28 CHARACTER widths are gone. The engine never counted characters -- GetStrTalkLen
    # sums glyph->width -- and the 29 was generalised from MSG_910, one narrow vanilla message.
    # A comment that still prices a channel in characters is describing a wrapper we deleted,
    # and mixing the units is what shipped ch05's moose scene at seven characters a line.
    #
    # KEY THESE ON THE UNIT, NOT ON A SENTENCE. The first sweep (#298) matched the phrasings it
    # could see, the second (#311) found three more in docstrings, and #393 found SEVEN more
    # the moment the chapter YAML joined the scan -- `29-char bubble`, `Text_BG wrap of 42`,
    # `~29-30 ch/line`, `the 29-wrap`, `29-column wrap`, `wraps at ~42`. Every one of them says
    # the same retired thing in a spelling the previous pattern did not anticipate, because a
    # pattern written from the hits in front of you only ever matches the hits in front of you.
    # So: a retired number ADJACENT TO A CHARACTER UNIT, however it is punctuated.
    r'(?:wraps?|wrapped|wrapping) (?:at|of|to) (?:the )?'
    r'(?:on-?map |scenic |full-screen |Text_?BG )?~?\s*(?:29|42|28)\b',
    r'(?<![\d.])~?\s*(?:28|29|42)\s*-?\s*(?:char|column)\w*',
    r'\b(?:28|29|30|42)(?:\s*-\s*\d+)?\s*ch\s*(?:/|per )\s*line',
    r'\b(?:28|29|42)[- ]wrap\b',
    r'(?:map[- ])?bubble\'?s? (?:own )?29\b', r'scenic 42\b', r'the on-map 28\b',
    r'(?:eruption|quake).{0,30}(?:wakes?|cracks?).{0,20}(?:Sahnar|sarcophagus)',
    r'Sahnar.{0,20}rises? (?:HOSTILE )?(?:at|with) the eruption',
    r'scene 6 (?:does not inherit|needs a backdrop)',
    r'the one place the twin fails us',
    # retired by #372 (2026-09-15): `run_checks` isolates every check, so one raising no
    # longer takes the gate down with it. The claim that it does was written down SIX times
    # (three comments in this file, two test docstrings, one in build_campaign) and each was
    # load-bearing rationale for how a guard handles its own errors -- exactly the shape the
    # registry exists for. A guard still catches what it can name; what changed is the blast
    # radius, not the duty.
    r'`?main\(?\)?`? (?:runs|calls) (?:every|~?\d+|all) checks? with (?:no|zero)',
    r'(?:no|zero) per-check (?:exception )?isolation in `?main',
    r'runs them with no isolation',
    # retired by #410 (2026-10-01): the engine changes are a patch series, engine/patches/,
    # applied with `git apply`. There is no hook module and no presence guard to cite.
    r'engine_hooks', r'check_engine_guards_present', r'string-patch(?:es| hooks?)',
    # NOT registered here: `hasPrepScreen`. It IS a dead field (FE7 leftover, chapterdata.h:37 --
    # false for every chapter, including ones that plainly have prep) and citing it as evidence is
    # exactly the mistake that produced a bogus "our prep is a divergence" claim on 2026-07-29.
    # But `build_campaign.py` already documents it as dead in the docstring a reader would hit
    # first, and DEAD_CONCEPTS would flag that warning too -- a guard that rejects its own warning
    # is worse than none. The durable fix is a pointer in AGENTS.md's Source-of-Truth table.
    #
    # retired by #298 (2026-08-21), and #311 found THREE docstrings still asserting it: a
    # scene's wrap is a PIXEL budget, so no channel is "42" or "29" wide any more. The first
    # sweep matched only two of the three, which is why the patterns below are keyed on the
    # numbers next to a channel word rather than on the sentences that happened to survive.
    # Deliberately not matching `_script_to_message`, which explains in the PAST TENSE that
    # this parameter used to invite "~42 for a full-screen scenic BG" -- that sentence is the
    # warning, and a guard that rejects its own warning is worse than none.
    r"width 42\b", r"backdrop's 42", r"\b42 for the full-screen",
    r"\b29 for the on-map",
    # retired by #391 (2026-09-17): decision ids are UNIQUE, not dense. Two branches in flight
    # each need an id, and the second taking the next free number -- the correct, collision-
    # avoiding move -- leaves a gap on whichever merges first. Nothing needs density: the index
    # sorts by id and its header counts records. Keyed tightly on DECISION/ADR ids, because
    # `dense` is load-bearing elsewhere and must keep matching nothing there -- gMsgTable[], the
    # GetMuImg array and the platform palette are all genuinely dense.
    # Each pattern refuses to fire on a NEGATED statement of the invariant: "decision ids are
    # unique, not dense" is the rule being stated correctly, and a guard that rejects its own
    # warning is worse than none (see `hasPrepScreen` and `_script_to_message` above).
    r'(?:decision|ADR)s? ids? (?:are|is|should be|must be|run)\b'
    r'(?:(?!\b(?:not|never|no|unique)\b)[^.\n]){0,40}\bdense',
    r'\b(?:decision|ADR)s? ids? should (?!not )run 1\.\.',
    r'(?<!not )(?<!never )(?<!no )dense (?:decision|ADR) ids?',
    # retired by #495: a chapter's gold is what its scenes and sites pay (economy.scene_gold)
    r'\bnet_gold\b',
    # retired by #545: the build stamps CA_BOSS on every chapter boss's row, a raw pid's included
    # (inject.raw_pids.stamp_boss_attributes), so no boss pays 40 less kill exp for riding one
    r'raw pids? (?:carr(?:y|ies)|has|have) no CA_BOSS',
    r'raw[- ]pid boss\b[^.\n]{0,60}\b(?:carries none|lacks CA_BOSS|40 less)',
    # retired by #510 (ADR 0406): PT_LEAKGUARD no longer raises on the first leak; it logs each,
    # puts it back, plays on and fails the run at its end listing them all
    r'\b(?:makes a run|it) raises? on the first\b',
    r'\bchanged raises,? naming the struct\b',
    r'\braises? naming the struct and the word\b',
]

# Hand-written source whose comments carry doctrine -- the same drift surface as
# docs. The decomp submodule, generated artifacts, and caches are not ours to lint.
CODE_GLOBS = ['tools/*.py', 'tools/inject/*.py', 'tools/inject/chapters/*.py', 'tools/wiki/*.py',
              'tools/playtest/*.py',
              'tools/playtest/*.lua', 'tools/*.sh', 'tools/playtest/*.sh',
              'engine/**/*.c', 'engine/**/*.h', 'engine/**/*.patch', 'Makefile']


def _docs():
    out = []
    for g in DOC_GLOBS:
        out += glob.glob(os.path.join(REPO, g), recursive=True)
    return [d for d in out if os.path.isfile(d)]


# A guard that cannot RUN on the job it is invoked from has to say who covers it instead, and
# that sentence used to be the only thing holding the coverage. `SKIP_COVERAGE` makes it a
# declaration: guard -> (test file, test name). `check_skip_claims_name_a_live_test` then holds
# it -- the named test must exist, be collected by `run_tests.py`, and CALL the guard, so
# deleting it, renaming it or fixture-ifying it fails the build instead of the coverage (#379).
#
# Only guards that claim coverage ELSEWHERE belong here. A guard that skips because there is
# genuinely nothing to check (no lua on PATH, submodule absent) makes no such claim.
SKIP_COVERAGE = {
    'check_documented_tileset':
        ('tools/test_check_chapter_schema.py',
         'test_every_shipped_chapter_agrees_with_its_build_tileset'),
    'check_personal_line_injection_routes':
        ('tools/test_check_chapter_schema.py', 'test_personal_line_routes_gate_passes'),
    'check_rescue_targets':
        ('tools/test_check_rescue_targets.py',
         'test_an_unreadable_TILESET_is_reported_not_silently_skipped'),
    'check_rescue_fuse_forecast':
        ('tools/test_check_rescue_fuse_forecast.py', 'test_the_check_never_fails_the_build'),
}

# What an import of one of those modules can actually raise on the lightweight `checks` job.
# NOT just ImportError: `map_placement_preview` opens the decomp's `terrains.h` at module
# scope, so with no submodule it raises FileNotFoundError -- #373's review caught a clause
# that would therefore have reddened every PR on the one job it was written to protect.
#
# And not OSError either, which was the first fix and was too wide: a genuine module-scope I/O
# failure (a path broken by a refactor, a permission error) would then be reported as an
# intentional coverage delegation on EVERY job, when it should escape and be reported by
# `run_checks` as a guard that could not run. Absent dependency, absent file -- nothing else.
SKIP_IMPORT_ERRORS = (ImportError, FileNotFoundError)


def _skip_covered_elsewhere(guard, exc):
    """Print the one legal form of "I could not run, and here is who did".

    Routed through the registry so the claim and the message cannot drift apart: the test
    named in the printed line is the same string the gate verifies.
    """
    claim = SKIP_COVERAGE.get(guard)
    if claim is None:
        # `check_skip_claims_name_a_live_test` makes this unreachable, but a bare KeyError
        # here would fire ONLY on the lightweight job -- the one nobody runs locally.
        print('%s: skipping (%s) -- NO COVERAGE DECLARED, add it to SKIP_COVERAGE' % (guard, exc))
        return
    rel, name = claim
    print('%s: skipping (%s; covered by %s::%s on the `tests` job)' % (guard, exc, rel, name))


def _covering_test_nodes(rel, name):
    """(source, node) for test `name` in `rel`, or a reason string it could not be resolved."""
    path = os.path.join(REPO, rel)
    if not os.path.isfile(path):
        return 'the file does not exist'
    with open(path, encoding='utf-8') as fh:
        text = fh.read()
    found = [n for n in ast.walk(ast.parse(text))
             if isinstance(n, ast.FunctionDef) and n.name == name]
    if not found:
        return 'no such test'
    if len(found) > 1:
        # Two classes can hold the same method name, and then "the covering test" names two
        # different tests -- one of which may be the fixture-only one.
        return 'the name is defined %d times, so the claim is ambiguous' % len(found)
    return ast.get_source_segment(text, found[0]), found[0]


def _calls_guard(node, guard):
    """True if the test body really CALLS `guard`, by AST rather than by substring.

    A substring match is satisfied by the guard's name surviving in a docstring or a comment
    after the call itself was fixture-ified -- which is the exact hole #379 exists to close."""
    for sub in ast.walk(node):
        if not isinstance(sub, ast.Call):
            continue
        func = sub.func
        if isinstance(func, ast.Attribute) and func.attr == guard:
            return True
        if isinstance(func, ast.Name) and func.id == guard:
            return True
    return False


def _is_skipped_test(node):
    """`@unittest.skip`/`skipIf`/`skipUnless` on the covering test makes it no coverage."""
    for dec in node.decorator_list:
        target = dec.func if isinstance(dec, ast.Call) else dec
        name = target.attr if isinstance(target, ast.Attribute) else getattr(target, 'id', '')
        if str(name).startswith('skip'):
            return True
    return False


def _helper_call_sites():
    """Guard names passed to `_skip_covered_elsewhere` in this file, by AST."""
    with open(os.path.abspath(__file__), encoding='utf-8') as fh:
        tree = ast.parse(fh.read())
    sites = []
    for node in ast.walk(tree):
        if not isinstance(node, ast.FunctionDef):
            continue
        for sub in ast.walk(node):
            if isinstance(sub, ast.Call) and getattr(sub.func, 'id', None) == \
                    '_skip_covered_elsewhere' and sub.args:
                literal = sub.args[0]
                sites.append((node.name, getattr(literal, 'value', None)))
    return sites


def check_skip_claims_name_a_live_test(fail):
    """A guard that SKIPS must name a test that exists, is collected, and CALLS it (#379).

    Four guards cannot run on the `checks` job -- it installs pyyaml, checks out no submodule,
    and they import `build_campaign` / `difficulty` / `map_placement_preview` /
    `chapter_status`. Each printed "the `tests` job's `make test` covers it" and returned. That
    was true when written, and a sentence is not a gate: fixture-ify the test it means and the
    guard covers nothing on either job while still printing the reassurance. This repo has
    shipped that shape -- `check_tile_changes_outlive_the_retarget` ran only via its own test
    file's subprocess, which no-ops exactly where the lightweight job needed it.

    Verified here: the file exists, `run_tests.py` collects it, the test is defined, and its
    body names the guard. The last one is what makes the claim load-bearing rather than
    decorative."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import run_tests
    collected = {os.path.relpath(p, REPO) for p in run_tests.test_files()}

    for guard, claimed in sorted(_helper_call_sites()):
        if claimed not in SKIP_COVERAGE:
            fail.append('%s calls _skip_covered_elsewhere(%r), which is not in SKIP_COVERAGE '
                        '-- the message would be wrong and the lookup would fail on the '
                        '`checks` job only' % (guard, claimed))
        elif claimed != guard:
            fail.append('%s claims coverage under the name %r -- a guard must declare its own'
                        % (guard, claimed))

    for guard, (rel, name) in sorted(SKIP_COVERAGE.items()):
        if not callable(globals().get(guard)):
            fail.append('SKIP_COVERAGE names %s, which is not a check in this file' % guard)
            continue
        if rel not in collected:
            fail.append('%s claims %s, which `run_tests.py` does not collect -- the coverage '
                        'would never run' % (guard, rel))
            continue
        resolved = _covering_test_nodes(rel, name)
        if isinstance(resolved, str):
            fail.append('%s claims %s::%s, but %s -- the skip message is now false'
                        % (guard, rel, name, resolved))
            continue
        src, node = resolved
        if _is_skipped_test(node):
            fail.append('%s claims %s::%s, which is decorated to SKIP -- coverage that never '
                        'runs is not coverage' % (guard, rel, name))
        if not _calls_guard(node, guard):
            fail.append('%s claims %s::%s, but that test does not call %s -- it was renamed, '
                        'fixture-ified or repointed, and the guard now covers nothing on '
                        'either job' % (guard, rel, name, guard))
        elif 'skipping' not in src:
            # The subtler half, and the one the first version of this gate missed. Proving the
            # test CALLS the guard does not prove the guard RAN: if the dependency goes missing
            # on the `tests` job too (pillow dropped from build.yml, a submodule checkout that
            # omits terrains.h), the guard skips there as well and a test asserting only
            # `fail == []` passes on an empty run. So the covering test has to assert it did
            # not skip, and that assertion is what is required here.
            fail.append('%s claims %s::%s, which never mentions `skipping` -- it therefore '
                        'passes just as happily when the guard SKIPPED on the tests job too. '
                        'Assert on the printed output, not only on an empty fail list'
                        % (guard, rel, name))


def _campaign_yamls():
    """Every campaign's top-level declaration file."""
    return sorted(glob.glob(os.path.join(REPO, 'campaigns', '*', 'campaign.yaml')))


def _handwritten_sources():
    out = []
    for g in CODE_GLOBS:
        out += glob.glob(os.path.join(REPO, g), recursive=True)
    # check.py hosts the DEAD_CONCEPTS registry and test_* files quote dead phrases
    # as regression fixtures -- both exempt, like decisions.md.
    me = os.path.abspath(__file__)
    return [p for p in out
            if os.path.isfile(p) and os.path.abspath(p) != me
            and not os.path.basename(p).startswith('test_')]


def check_python_compiles(fail):
    import compileall
    if not compileall.compile_dir(os.path.join(REPO, 'tools'), quiet=1):
        fail.append('tools/ has a Python file that does not compile')


# The canaries (#407) re-prove that every check can fail: 49 real check runs, ~55 CPU-seconds,
# and the test phase is throughput-bound, so they cost the hook ~15s wherever they sit. Their
# answer moves when CHECK code moves (any Python under tools/ -- check logic lives in callsites,
# declared, matrix, inject.hosts and more) or when a file a canary DOCTORS moves the anchor it
# plants at, or reads to aim it (CANARY_FILES, read from CANARY_FILE). The pre-commit hook (MS_PRECOMMIT=1) runs
# them only then; `make check`, `make test` and CI always do.
def _canary_input_files():
    with open(os.path.join(REPO, CANARY_FILE), encoding='utf-8') as fh:
        tree = ast.parse(fh.read(), CANARY_FILE)
    for node in tree.body:
        if (isinstance(node, ast.Assign) and len(node.targets) == 1
                and getattr(node.targets[0], 'id', None) == 'CANARY_FILES'):
            return set(ast.literal_eval(node.value))
    raise ValueError('%s has no literal CANARY_FILES tuple' % CANARY_FILE)


def _staged_files():
    """What this commit stages. Keeps GIT_INDEX_FILE, which `_git` strips: under
    `git commit -a` / `git commit <paths>` the hook runs against a TEMPORARY index, and the
    default one would say nothing is staged."""
    import subprocess
    env = {k: v for k, v in os.environ.items()
           if not k.startswith('GIT_') or k == 'GIT_INDEX_FILE'}
    # --no-renames: a staged rename must list its OLD path too, which a test may still open
    # by name. -z: no quoting of unusual paths.
    r = subprocess.run(['git', '-C', REPO, 'diff', '--cached', '--name-only', '--no-renames',
                        '-z'], capture_output=True, text=True, env=env)
    if r.returncode != 0:
        return None                      # unknown -- and unknown must RUN the canaries
    return [p for p in r.stdout.split('\0') if p.strip()]


def _hook_staged():
    """What this commit stages under the pre-commit hook; None outside it, or when unknown."""
    return _staged_files() if os.environ.get('MS_PRECOMMIT') == '1' else None


def _hook_skips_canaries(staged):
    """`staged` is _staged_files() under the hook, None outside it or when unknown."""
    if staged is None:
        return False
    inputs = _canary_input_files()
    return not any((path.startswith('tools/') and path.endswith('.py')) or path in inputs
                   for path in staged)


def check_tests_pass(fail):
    """Run the Python unit tests (tools/test_*.py AND tools/playtest/test_*.py). The combat
    math in fe_combat.py is the difficulty engine's arbiter -- a silent regression there
    mis-grades every chapter.

    The playtest directory was outside this glob until 2026-08-06 (#236), so its Python
    tests -- the pure formatting/diff logic that is supposed to keep the emulator out of
    the loop -- ran only when someone invoked them by hand. `unittest discover -s tools`
    does not reach them either (the directory is not an importable package), so the glob
    is the only gate. Coverage nothing runs is not coverage."""
    import subprocess
    # Several tests read the FE8 decomp via `git -C fireemblem8u show HEAD:...`
    # (vanilla_decomp_text). When the submodule isn't checked out -- the lightweight CI
    # `checks` job omits it (2.3GB) -- they cannot run; that job instead leans on CI's
    # `tests` job (submodule + deps), which runs `make test`. Skip here so the drift guard
    # stays decoupled from the heavy checkout. Locally the submodule is present, so the
    # pre-commit hook and `make check` still run the full suite.
    # NOTE: this said "the `build` job" until #382 split `make test` out of it. If the job
    # names move again, every skip message below has to move with them -- which is the
    # argument in #379 for machine-checking these claims instead of asserting them in prose.
    if not os.path.isdir(os.path.join(REPO, 'fireemblem8u', 'src')):
        print('check_tests_pass: skipping unit tests (fireemblem8u submodule not checked '
              'out; the CI `tests` job runs `make test`)')
        return
    # tools/run_tests.py is the one runner; `make test` invokes the same module, so the
    # gate and the target can never drift into testing different sets (#382).
    import run_tests
    paths = run_tests.test_files()
    staged = _hook_staged()
    if _hook_skips_canaries(staged):
        paths = [p for p in paths if not os.path.basename(p).startswith('test_check_canaries')]
        print('check_tests_pass: canaries skipped in the hook -- no tools/ Python and no file '
              'a canary doctors is staged; `make check`, `make test` and CI run them')
    if staged is not None:
        # The hook runs only the tests a staged path can reach, from what each one read on its
        # last passing run (run_tests.affected, #579). A test with no record, a failing one,
        # or one that ran a subprocess the tracer cannot see into always runs.
        whole = len(paths)
        paths = run_tests.affected(paths, staged)
        print('check_tests_pass: %d of %d test files can reach a staged path; `make check`, '
              '`make test` and CI run them all' % (len(paths), whole))
    for rel, output in run_tests.run(paths):
        tail = output.strip().splitlines()
        fail.append('unit tests fail: %s (%s)' % (rel, tail[-1] if tail else 'see output'))


# gen_symbols.py outputs, gitignored and absent in CI -- a gate that fails on a missing
# generated file is a gate nobody can keep green.
GENERATED_LUA = ('tools/playtest/symbols.lua', 'tools/playtest/procscr.lua')

# DISCOVERED, not listed: harness.lua dofiles nine chunks and the hand-written tuple named
# four, so a syntax error in recorder.lua or liveness.lua killed every scenario with this
# gate green (#241). Same defect #138 closed for chapters -- a list you must remember to
# update is not a gate.
LUA_CHUNKS = tuple(sorted(
    os.path.relpath(p, REPO)
    for p in glob.glob(os.path.join(REPO, 'tools', 'playtest', '*.lua'))
    if os.path.relpath(p, REPO) not in GENERATED_LUA))


def lua_compile_error(path):
    """None if the chunk COMPILES, else the interpreter's message.

    Two traps, both of which make this silently useless if you get them wrong:
      * `loadfile` returns `nil, err`; it does not raise. The probe must test the
        result explicitly or it exits 0 on a broken file and asserts nothing.
      * the path goes in through the environment, not as an argv tail. `lua -e CODE
        FILE` treats FILE as a script to *execute*, so the probe would run harness.lua
        -- which fails on missing emulator globals and looks like a compile error.
    """
    env = dict(os.environ, LUA_CHUNK_PATH=path)
    probe = ('local f, err = loadfile(os.getenv("LUA_CHUNK_PATH"))\n'
             'if not f then io.stderr:write(tostring(err)) os.exit(1) end\n')
    r = subprocess.run([shutil.which('lua') or 'lua', '-e', probe],
                       capture_output=True, text=True, env=env)
    if r.returncode == 0:
        return None
    detail = (r.stderr or r.stdout).strip().splitlines()
    return detail[-1] if detail else 'unknown error'


def check_lua_chunks_load(fail):
    """The playtest Lua must COMPILE. Nothing else checks this: check_playtest_matrix
    only parses harness.lua textually for scenario names, and a syntax/limit error is
    invisible until mGBA loads it minutes later.

    The specific hazard is Lua's ceiling of 200 local variables per function. harness.lua
    is one very large main chunk, so enough routine edits could cross it
    -- and crossing it kills every scenario simultaneously, a total outage rather than a
    single red row. #236 crossed it and caught it only by hand. How much room is actually
    left is MEASURED by check_lua_local_headroom below, never written down.

    loadfile COMPILES without executing, so the emulator globals the chunk needs at
    runtime (emu, SYM, PLAYTEST_*) are irrelevant here."""
    if shutil.which('lua') is None:
        # CI's lightweight `checks` job has no Lua, same reasoning as check_tests_pass.
        print('check_lua_chunks_load: skipping (no lua on PATH; brew install lua)')
        return
    for rel in LUA_CHUNKS:
        err = lua_compile_error(os.path.join(REPO, rel))
        if err:
            fail.append('%s does not compile: %s' % (rel, err))


class LuaChunkError(Exception):
    """A chunk does not compile at all, so its headroom is not a number."""


# Probes go at the TOP of the chunk, and the reason is worth keeping: every attempt to
# insert them near the END is ambiguous, and each ambiguity reads as the opposite of the
# truth.
#
#   * appending after a trailing `return` is a syntax error, so every module reported 0 free
#     -- a nearly empty file reported as full, which FAILS THE BUILD;
#   * inserting before the last column-0 `return` misses an INDENTED one (same 0-free lie),
#     and lands inside a nested function when that return is in one -- where the probe
#     measures the FUNCTION's budget. A chunk sitting at exactly 200 top-level locals then
#     reports full headroom and sails through the guard, which is the failure that matters
#     most here;
#   * a file with no trailing newline turned `end` + `local __p` into `endlocal __p`.
#
# The top of a chunk has none of that. A chunk is a block of statements and a local
# declaration is a valid first statement, so a prepended probe is unambiguously chunk-level
# whatever the file ends with. Lua counts the 200 per function, not per position, so where
# in the block they are declared does not change the answer.
_SHEBANG = re.compile(r'\A#[^\n]*\n')


def _with_probes(body, n):
    """`body` with `n` chunk-level probe locals prepended.

    After a `#!` line if there is one -- Lua accepts one only as the very first line.
    """
    if not n:
        return body
    probes = ''.join('local __headroom_probe%d = %d\n' % (i, i) for i in range(n))
    m = _SHEBANG.match(body)
    at = m.end() if m else 0
    return body[:at] + probes + body[at:]


def lua_local_headroom(path, probe_max=8):
    """How many more top-level `local`s `path` can take before it stops compiling.

    Measured by inserting them, because there is no way to ask Lua: the limit counts what
    the compiler allocates, not what a regex can see (upvalues, `for` control variables,
    locals inside the chunk's own blocks).

    Raises LuaChunkError if the chunk does not compile as it stands. Reporting that as 0
    would name the wrong problem -- and 0 is the number that fails the build.
    """
    with open(path, encoding='utf-8') as f:
        body = f.read()

    def compiles(text):
        fd, tmp = tempfile.mkstemp(suffix='.lua')
        try:
            with os.fdopen(fd, 'w') as f:
                f.write(text)
            return lua_compile_error(tmp)
        finally:
            os.unlink(tmp)

    err = compiles(body)
    if err is not None:
        raise LuaChunkError('%s does not compile, so it has no headroom to measure: %s'
                            % (os.path.relpath(path, REPO), err))
    for extra in range(probe_max + 1):
        if compiles(_with_probes(body, extra + 1)) is not None:
            return extra
    return probe_max


# harness.lua's top-level local count, RATCHETED. It may only go DOWN.
#
# This is not a fact about the code that could be computed instead (decisions.md -> "If a
# number about our own code can be computed, compute it"). It is a POLICY threshold, like a
# coverage floor: the computed number is checked against it on every run, so it cannot
# silently drift -- the guard fails in BOTH directions, and a reduction is only accepted
# once this constant comes down with it.
#
# Why a ratchet rather than more headroom: growth was 73 infrastructure locals in one
# quarter against the handful that were then free (#327). Freezing the count redirects the next helper into a
# module, and modules expand by ADDING FILES, which has no ceiling. That is what makes this
# scale; thinning the tail only makes it comfortable.
HARNESS_TOP_LEVEL_LOCALS = 156

# `[ \t]`, never `\s`: `\s` matches a NEWLINE, so `local controllerFault` followed by
# `local function log` merged into one match and the count came out one short. A counter
# that is quietly off by one is worse than none here -- it is the ratchet's whole input.
_LUA_TOP_LEVEL_LOCAL = re.compile(
    r'^local[ \t]+(function[ \t]+)?([A-Za-z0-9_,][A-Za-z0-9_, \t]*)', re.M)


def lua_top_level_locals(path):
    """How many top-level local NAMES a chunk declares.

    Names, not lines: `local a, b, c = 1, 2, 3` spends three slots, and six declarations in
    harness.lua are multi-name. Counting lines reports 190 where the compiler allocates 198,
    and the gap is exactly the kind of quiet 8-slot error this file exists to prevent.
    """
    with open(path, encoding='utf-8') as fh:
        body = fh.read()
    total = 0
    for m in _LUA_TOP_LEVEL_LOCAL.finditer(body):
        if m.group(1):                       # `local function foo(` -- one name
            total += 1
            continue
        total += len([n for n in m.group(2).split(',') if n.strip()])
    return total


def check_harness_local_ratchet(fail):
    """`harness.lua`'s top-level local count may not grow (#327).

    The ceiling kills every scenario at once, so the question is
    not "is there room today" but "where does the next helper go". Frozen here, it goes into
    a module -- the pattern harness.lua already uses for ten of them -- and module count has
    no limit. Without the freeze, the measured rate (73 infrastructure locals per quarter)
    spends the remaining slack in about a week of tooling work.

    Fails BOTH ways on purpose. Growth is the regression. A reduction is good news that must
    still land here, or the ratchet quietly loosens to whatever the file happened to reach.
    """
    path = os.path.join(REPO, 'tools/playtest/harness.lua')
    actual = lua_top_level_locals(path)
    if actual > HARNESS_TOP_LEVEL_LOCALS:
        fail.append(
            'harness.lua declares %d top-level locals, up from the ratcheted %d. Lua caps a '
            'chunk at 200 and breaching it stops every scenario at once, so a new helper '
            'goes in a MODULE (the file already dofiles ten) or hangs off an existing table '
            '(INSPECT, TUNE) -- not here (#327).'
            % (actual, HARNESS_TOP_LEVEL_LOCALS))
    elif actual < HARNESS_TOP_LEVEL_LOCALS:
        fail.append(
            'harness.lua is down to %d top-level locals from %d -- good. Lower '
            'HARNESS_TOP_LEVEL_LOCALS in tools/check.py to %d in the same commit, or the '
            'ratchet loosens to whatever the file last happened to reach (#327).'
            % (actual, HARNESS_TOP_LEVEL_LOCALS, actual))


def check_lua_local_headroom(fail, paths=None):
    """Report the REMAINING local slots in EVERY playtest chunk, and fail at zero.

    The margin used to be prose -- "two free slots", repeated in harness.lua, in this
    file and in HANDOFF.md -- and it was wrong in all three places within one PR of being
    written, because #240 spent a slot and updated no comment. A hand-maintained number
    about a limit whose breach kills every scenario at once is the wrong shape, so it is
    computed here and printed on every run (#241).

    Zero is a build failure rather than a warning: at zero the next helper anyone adds
    takes the whole harness down, and the fix (hang it off INSPECT/TUNE, or move logic to
    controller.lua) is cheap only while it is still a choice."""
    if shutil.which('lua') is None:
        print('check_lua_local_headroom: skipping (no lua on PATH; brew install lua)')
        return
    probe_max, roomy = 8, 0
    chunks = paths or [os.path.join(REPO, rel) for rel in LUA_CHUNKS]
    for path in chunks:
        rel = os.path.relpath(path, REPO)
        try:
            free = lua_local_headroom(path, probe_max=probe_max)
        except LuaChunkError as exc:
            # check_lua_chunks_load reports the syntax error itself; refusing to print a
            # number here is the point -- 0 would name the wrong problem and demand the
            # wrong fix.
            fail.append('%s: headroom not measurable (%s)' % (rel, exc))
            continue
        # Only the tight ones are printed. Twenty lines of "8+" buried the one number that
        # matters, and a report nobody reads is the same as no report.
        if free < probe_max:
            print('%s: %d top-level local slot(s) free of Lua\'s 200-local ceiling'
                  % (rel, free))
        else:
            roomy += 1
        if free == 0:
            fail.append(
                '%s has NO room under the 200-local ceiling -- the next top-level local '
                'stops the whole chunk loading and every scenario dies at once. Hang the '
                'new helper off an existing table in that file, or move it into a NEW '
                'chunk -- module count has no ceiling (#327).' % rel)
    if roomy:
        print('%d other Lua chunk(s): %d+ slots free' % (roomy, probe_max))


def check_hosted_chapters_declared(fail):
    """Every hosted chapter must declare the ChapterEventGroup its injector fills, and no
    two may claim one host slot.

    `inject.hosts.hosted_chapters()` enforces both while DISCOVERING chapters from the
    registry's constants; this runs it early, without the decomp submodule, so a bad
    declaration fails in 0s rather than at ROM-build time. The deeper check -- that the
    retargeted slot actually resolves to that group in the vanilla asset table -- lives in
    HostChapterEventGroup (tools/test_inject_hosting.py), which needs the submodule.

    Why it is worth a rule at all: retargeting a host slot's MAP ids alone is enough to
    make a chapter look right while it runs the host slot's roster and scripts, so this
    class of mistake is silent and total (docs/adding-a-chapter.md step 4).

    Imports inject.hosts, NEVER build_campaign: this job installs pyyaml and nothing else,
    and build_campaign pulls in Pillow at module scope -- the first version of this lint
    failed every push with "No module named 'PIL'", a red check naming the wrong problem.
    Same rule check_purple_bank_blankers_known states for its own constants (#241)."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        from inject import hosts
    except Exception as exc:                      # pragma: no cover - import guard
        fail.append('inject.hosts does not import: %s' % exc)
        return
    finally:
        sys.path.remove(os.path.join(REPO, 'tools'))
    try:
        hosts.hosted_chapters()
    except ValueError as exc:
        fail.append('hosted chapters: %s' % exc)
        return
    try:
        stranded = hosts.undeclared_injectors()
    except (OSError, SyntaxError) as exc:         # pragma: no cover - source-read guard
        fail.append('hosted chapters: cannot read the injector source: %s' % exc)
        return
    if stranded:
        fail.append(
            'inject_%s exists but enrols nothing -- declare %s_HOST_INDEX + '
            '%s_EVENT_GROUP in tools/inject/hosts.py, or every guard built on the registry '
            'passes with one chapter fewer and no complaint'
            % (stranded[0], stranded[0].upper(), stranded[0].upper()))


def check_yaml_parses(fail):
    import yaml
    for f in glob.glob(os.path.join(REPO, 'campaigns/**/*.yaml'), recursive=True):
        try:
            yaml.safe_load(_read_text(f))
        except Exception as e:
            fail.append('YAML does not parse: %s (%s)' % (os.path.relpath(f, REPO), e))


def check_chapter_status(fail):
    """Every chapter YAML must declare its maturity: `status: active|complete|planned`.
    Vertical-slice workflow -- `planned` chapters are non-authoritative brainstorm SEED (enemy
    roster/levels re-grounded against vanilla + party data on arrival), `active` ones are
    built/in-progress with grounded combat data, and `complete` ones Nicolas has signed off. Invariant: a `planned` chapter must NOT be `balance_locked: true`
    -- you cannot lock the parity of a chapter whose enemies are an ungrounded sketch (that
    half-state is exactly what makes the difficulty curve and readers treat a seed as truth)."""
    for rel, d in _chapters():
        status = d.get('status')
        if status not in ('active', 'complete', 'planned'):
            fail.append('%s: missing/invalid `status` (must be active|complete|planned, got %r)'
                        % (rel, status))
        elif status == 'planned' and d.get('balance_locked'):
            fail.append('%s: status:planned cannot be balance_locked:true -- a planned '
                        'chapter is an ungrounded seed; ground it and flip to active first' % rel)


def _personal_line_route_violations(rel, d, injected_ids, slot_ids):
    """A declared `personal:` line must have exactly ONE route into the built ROM.

    A route is RAW_PID_PERSONAL_SOURCES (a raw pid's empty row) or SLOT_PERSONAL_SOURCES (a
    vanilla slot whose own line the authored one replaces). Two ways to get this wrong, both
    silent before #284:
      * declared and never injected -- `RAW_PID_PERSONAL_SOURCES` is what carries a line into
        gCharacterData, and a raw pid missing from it keeps its all-zero gap. The chapter then
        MEASURES fixed and PLAYS naked, which is exactly how ch03's grell shipped;
      * declared for a unit deployed on a vanilla CHARACTER slot, which already carries that
        character's own line in the ROM. The YAML block cannot reach the slot, and the tool
        prefers it, so it REPLACES a real line with a smaller invented one -- understating the
        boss further than the bug that opened #284, with every gate green.
    """
    out = []
    for unit in _personal_bearers(d):
        if not unit.get('personal'):
            continue
        uid = unit.get('id')
        if uid in injected_ids:
            continue
        if uid in slot_ids:
            out.append('%s: enemy %r declares `personal:` but deploys on a vanilla character '
                       'slot that already carries its own line (ENEMY_BASE_SLOT) -- the block '
                       'never reaches the ROM and hides the real line from the metric; delete '
                       'it, or add the slot to SLOT_PERSONAL_SOURCES to write it over the '
                       "slot's line" % (rel, uid))
        else:
            out.append('%s: enemy %r declares `personal:` with no way into the ROM -- add it to '
                       'RAW_PID_PERSONAL_SOURCES, or the boss will measure '
                       'fixed and play as a naked class base' % (rel, uid))
    return out


# Mirrors inject.raw_pids.ENEMY_ROSTER_KEYS. Named here rather than imported because this
# module's `checks` CI job runs on a bare interpreter with no Pillow and no submodule, so it
# must stay import-free; the schema tests fail if the two ever diverge.
ROSTER_KEYS = ('enemy_units',)
# Mirrors inject.raw_pids.PLACED_ROSTER_KEYS (every key that places a body), same reason.
PLACED_ROSTER_KEYS = ROSTER_KEYS + ('neutral_units', 'green_allies')


def _roster_entries(d):
    """Every enemy entry a chapter dict fields, across all of its roster keys."""
    return [u for key in ROSTER_KEYS for u in (d.get(key) or []) if isinstance(u, dict)]


def _personal_bearers(d):
    """`inject.raw_pids.personal_bearers`, import-free: the roster and the rescue hulls."""
    return _roster_entries(d) + [b for b in d.get('rescue_boats') or [] if isinstance(b, dict)]


def check_personal_line_injection_routes(fail):
    """#284's guard: every authored boss line reaches the game, and every mapped slot is real.

    Covers the registries from both ends -- a `personal:` block with no injection route, and an
    `ENEMY_BASE_SLOT` key naming a unit no chapter fields (a rename leaves the key stale and
    silently reverts that boss to its pre-#284 measurement).

    The registries live in build_campaign, which pulls in the art pipeline (Pillow). The `checks`
    CI job runs on a bare interpreter with neither Pillow nor the submodule, so this skips there
    exactly as the submodule-dependent checks do -- `make test` in the `tests` job drives the
    same public gate through test_check_chapter_schema, so nothing goes unchecked.
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        import inject.cast
        import inject.raw_pids
    except SKIP_IMPORT_ERRORS as exc:
        _skip_covered_elsewhere('check_personal_line_injection_routes', exc)
        return
    route_tables = (('RAW_PID_PERSONAL_SOURCES', inject.raw_pids.RAW_PID_PERSONAL_SOURCES),
                    ('SLOT_PERSONAL_SOURCES', inject.raw_pids.SLOT_PERSONAL_SOURCES))
    routed = {uid: name for name, table in route_tables for _yaml, uid in table.values()}
    injected_ids = set(routed)
    slot_ids = set(inject.cast.ENEMY_BASE_SLOT)
    seen = set()
    for rel, d in _chapters():
        fail.extend(_personal_line_route_violations(rel, d, injected_ids, slot_ids))
        seen.update(u.get('id') for u in _personal_bearers(d))
    for uid in sorted(slot_ids - seen):
        fail.append('ENEMY_BASE_SLOT maps %r, which no chapter fields -- a stale key silently '
                    'drops that boss back to a naked-class-base measurement (#284)' % uid)
    for uid in sorted(injected_ids - seen):
        fail.append('%s names enemy %r, which no chapter fields' % (routed[uid], uid))


def _chapters():
    """Yield (relpath, parsed_dict) for every chapter YAML. THE chapter iterator --
    per-chapter gates consume this so the glob + parse-error policy (parse errors
    are check_yaml_parses' job) lives in one place."""
    import yaml
    for f in sorted(glob.glob(os.path.join(REPO, 'campaigns/*/chapters/ch*.yaml'))):
        try:
            d = yaml.safe_load(_read_text(f)) or {}
        except Exception:
            continue
        yield os.path.relpath(f, REPO), d


def _int_pair(v):
    """True for a [col, row] coordinate pair of real ints (bool is an int subtype
    but a YAML `yes` is never a coordinate)."""
    return (isinstance(v, list) and len(v) == 2
            and all(isinstance(c, int) and not isinstance(c, bool) for c in v))


def _unit_entry_violations(rel, kind, entries, cast=()):
    """Entries of a roster list (player_units / green_allies) must be mappings
    carrying what the injectors index: id/class/level/position ([col, row]). A cast member
    (ch03's green Trex) takes class and level from his unit file, so he names only where he
    stands: repeating them here would be a second copy to drift."""
    msgs = []
    for g in entries or []:
        if not isinstance(g, dict):
            msgs.append('%s: %s entry %r must be a mapping (id/class/level/'
                        'position ...)' % (rel, kind, g))
            continue
        keys = ('id', 'position') if g.get('id') in cast else ('id', 'class', 'level', 'position')
        missing = [k for k in keys if k not in g]
        if missing:
            msgs.append('%s: %s entry %r missing %s'
                        % (rel, kind, g.get('id', '?'), ', '.join(missing)))
        elif not _int_pair(g['position']):
            msgs.append('%s: %s entry %r position must be a [col, row] int pair '
                        '(got %r)' % (rel, kind, g['id'], g['position']))
    return msgs


def _chapter_deployment_violations(rel, d, cast=()):
    """Schema violations for one parsed chapter YAML (pure; unit-tested in
    test_check_chapter_schema.py). The normalized shape (#107, audit 2.2): ALL
    deployment data lives under the `deployment:` block (deploy_limit,
    deploy_slots, note, green_allies); `player_units:` is the one alternative,
    reserved for a fixed-roster chapter with no prep screen (`is_prologue: true`
    gates it structurally, not by convention)."""
    msgs = []
    for legacy in ('deploy_limit', 'deploy_slots'):
        if legacy in d:
            msgs.append('%s: top-level `%s` -- deployment data lives under the '
                        '`deployment:` block (#107 normalized schema)' % (rel, legacy))
    has_pu, has_dep = 'player_units' in d, 'deployment' in d
    if has_pu == has_dep:
        msgs.append('%s: a chapter expresses its roster as EITHER `player_units:` '
                    '(fixed roster, no prep screen) OR a `deployment:` block -- '
                    'found %s' % (rel, 'both' if has_pu else 'neither'))
    if has_pu:
        if not d.get('is_prologue'):
            msgs.append('%s: `player_units:` is the fixed-roster prologue shape -- '
                        'a prep-screen chapter takes a `deployment:` block '
                        '(is_prologue: true gates the exception)' % rel)
        msgs.extend(_unit_entry_violations(rel, 'player_units', d['player_units']))
    if not has_dep:
        return msgs
    dep = d.get('deployment')
    if not isinstance(dep, dict):
        msgs.append('%s: `deployment:` must be a mapping' % rel)
        return msgs
    limit = dep.get('deploy_limit')
    limit_ok = isinstance(limit, int) and not isinstance(limit, bool) and limit > 0
    if limit is not None and not limit_ok:
        msgs.append('%s: deployment.deploy_limit must be a positive int (got %r)'
                    % (rel, limit))
    slots = dep.get('deploy_slots')
    if slots is not None and not isinstance(slots, list):
        msgs.append('%s: deployment.deploy_slots must be a list of [col, row] '
                    'pairs (got %r)' % (rel, slots))
        slots = None
    if slots is not None:
        bad = [s for s in slots if not _int_pair(s)]
        if bad:
            msgs.append('%s: deployment.deploy_slots entries must be [col, row] '
                        'int pairs (first bad: %r)' % (rel, bad[0]))
        # One typo shouldn't cascade: the match rule only fires when the limit
        # itself parsed clean (missing limit still counts as a mismatch).
        if (limit is None or limit_ok) and len(slots) != limit:
            msgs.append('%s: deployment.deploy_slots (%d) must match '
                        'deployment.deploy_limit (%r) -- the slot list IS the cap '
                        'template' % (rel, len(slots), limit))
    if d.get('status') in ('active', 'complete') and limit is None:
        msgs.append('%s: an active chapter with a `deployment:` block needs a '
                    'machine-readable deployment.deploy_limit (prose notes are for '
                    'planned seeds)' % rel)
    msgs.extend(_unit_entry_violations(rel, 'deployment.green_allies',
                                       dep.get('green_allies'), cast))
    return msgs


def check_chapter_location(fail):
    """Every chapter names where it happens (`location:`). The wiki's infobox and the plan read
    it; without it a chapter's place lived only in prose, and every built chapter showed blank
    (#486)."""
    for rel, d in _chapters():
        if not str(d.get('location') or '').strip():
            fail.append('%s: missing `location:` (where the chapter happens)' % rel)


def check_recruits_have_unit_files(fail):
    """Every unit a chapter recruits has a unit file under pcs/ or npcs/. A recruit named only
    in `post_chapter` is a unit nothing else can describe (#486: Meriwa, Esio Trot and the White
    Moose joined in ch07-ch08 with no file, so every reader fell back to a raw id)."""
    for rel, d in _chapters():
        camp = os.path.join(REPO, *rel.split('/')[:2])
        pc = d.get('post_chapter') or {}
        for key in ('units_available_to_recruit', 'units_recruited_in_chapter'):
            for r in pc.get(key) or []:
                uid = r.get('id') if isinstance(r, dict) else r
                if uid and not any(os.path.isfile(os.path.join(camp, sub, uid + '.yaml'))
                                   for sub in ('pcs', 'npcs')):
                    fail.append('%s: recruits %r, which has no pcs/ or npcs/ file' % (rel, uid))


@functools.lru_cache(maxsize=None)
def _slot_tables(camp):
    """campaign.yaml's `cast_slots`/`guest_slots`. inject.cast reads the same tables but
    imports Pillow, which the bare `checks` job does not have, so this reads them itself --
    once per campaign."""
    import yaml
    for path in _campaign_yamls():
        if os.path.dirname(path) == camp:
            with open(path, encoding='utf-8') as f:
                d = yaml.safe_load(f) or {}
            return dict(d.get('cast_slots') or {}), dict(d.get('guest_slots') or {})
    return {}, {}


def check_unit_faces_bound(fail):
    """A unit's `face:` names a bust the build dresses (campaign.yaml `cast_slots` or
    `guest_slots`, with its PNG), and a unit whose id IS such a bust declares it. The face used
    to be knowable only from cast.py's tables, so ch01's boss (`goblin-chief`, wearing izobai.png)
    had no face any reader could find (#486)."""
    for rel, d in _chapters():
        camp = os.path.join(REPO, *rel.split('/')[:2])
        cast, guests = _slot_tables(camp)
        bound = set(cast) | set(guests)
        deployment = d.get('deployment') if isinstance(d.get('deployment'), dict) else {}
        placed = [u for key in PLACED_ROSTER_KEYS + ('player_units',) for u in d.get(key) or []]
        for u in placed + list(deployment.get('green_allies') or []):
            if isinstance(u, dict):
                face, uid = u.get('face'), u.get('id')
                if face and face not in bound:
                    fail.append('%s: %s wears face %r, which no slot table dresses'
                                % (rel, uid, face))
                elif face and not os.path.isfile(os.path.join(camp, 'portraits', face + '.png')):
                    fail.append('%s: %s wears face %r, which has no portraits/%s.png'
                                % (rel, uid, face, face))
                if uid in bound and face != uid:
                    fail.append('%s: %s has a bust of its own (%s.png) but declares face %r'
                                % (rel, uid, uid, face))


def check_chapter_deployment_schema(fail):
    """The normalized chapter deployment schema (#107): kills the audit-2.2 drift
    where no two chapters expressed their roster the same way (four shapes across
    9 files). The injectors and difficulty.py read ONE shape; this gate keeps new
    chapters on it."""
    for rel, d in _chapters():
        cast, _guests = _slot_tables(os.path.join(REPO, *rel.split('/')[:2]))
        fail.extend(_chapter_deployment_violations(rel, d, set(cast)))


def check_chapter_yaml_schema(fail):
    """Every chapter YAML key is one `tools/chapter_schema.py` names (#411). The loaders refuse a
    bad key too; this is the same check in the first second of `make check`, with no build."""
    import chapter_schema
    for rel, d in _chapters():
        fail.extend(chapter_schema.violations(rel, d))


# ch03 registers its map changes through _inject_ch03_tile_changes, a per-chapter wrapper
# around _inject_tile_changes. A guard matching only the bare name never sees it, so the
# chapter drops out of the gate entirely and looks identical to one with no tile changes at
# all.
TILE_CHANGE_CALL = re.compile(r'_inject_(?:ch\w+_)?tile_changes')


def _tile_change_call_offset(body):
    """Offset of the first tile-change registration in an injector body, wrapper or not."""
    m = TILE_CHANGE_CALL.search(body)
    return m.start() if m else -1


def _tile_change_injectors_seen(text):
    """Which chapter injectors this guard actually inspects.

    The guard skips an injector where it finds no tile-change call. That is right for a
    chapter with no map changes and a blind spot for one whose call it cannot recognise --
    and from outside the two are the same silence. This makes the covered set assertable.
    """
    seen = []
    for m in re.finditer(r'^def (inject_ch\w+)\(.*?(?=^def |\Z)', text, re.M | re.S):
        if _tile_change_call_offset(m.group(0)) != -1:
            seen.append(m.group(1))
    return seen


def _tile_change_order_violations(text):
    """Within one chapter injector, _inject_tile_changes must follow _retarget_host_chapter.

    _retarget_host_chapter ZEROES the host slot's map.changeLayerId when it repurposes the
    slot; _inject_tile_changes is what points that field at the chapter's own map-change
    table. Call them the other way round and the zero wins: the table is emitted and
    registered in gChapterDataAssetTable, the slot points at entry 0, and every tile change
    in the chapter silently never happens -- no build error, no missing symbol.

    ch02 shipped exactly that (#335). Its two Targos huts could not be sacked OR closed on a
    visit, because AiPillageAction -> StartAvailableTileEvent -> CallTileChangeEvent looks the
    change up through GetMapChangeIdAt, which reads the layer the slot points at. A raider
    stood on a village for twelve turns doing nothing, which reads as broken AI rather than a
    misordered pair of injector calls.
    """
    msgs = []
    for m in re.finditer(r'^def (inject_ch\w+)\(.*?(?=^def |\Z)', text, re.M | re.S):
        name, body = m.group(1), m.group(0)
        tile = _tile_change_call_offset(body)
        retarget = body.find('_retarget_host_chapter')
        if tile == -1 or retarget == -1:
            continue
        if tile < retarget:
            msgs.append(
                '%s(): _inject_tile_changes runs BEFORE _retarget_host_chapter, which zeroes '
                'map.changeLayerId -- the chapter\'s map-change table is emitted but the host '
                'slot points at gChapterDataAssetTable[0], so no tile change in the chapter '
                'ever fires (villages cannot be sacked or closed). Move the tile-change call '
                'after the retarget.' % name)
    return msgs


def check_tile_changes_outlive_the_retarget(fail):
    """A chapter's tile-change layer must survive its host retarget (#335)."""
    fail.extend(_tile_change_order_violations(_injector().defs_source()))


# ── The injector has ONE source reader (#389) ─────────────────────────────────────────
# Files that name build_campaign.py for a reason other than reading its SOURCE. Everything
# else reads the injector through `inject.source`, which spans every file #389 moves code
# into; a guard that opened the old path would go quiet when its target moved, not fail.
INJECTOR_PATH_NAMERS = {
    'tools/inject/source.py': 'it IS the reader',
    'tools/injection_fingerprint.py': 'it RUNS the injector as a subprocess',
    'tools/probe_invalidation.py': 'it RUNS the injector as a subprocess',
    'tools/test_playtest_matrix.py': 'it touches the file to prove the ROM-input digest moves',
    'tools/test_injector_source.py': 'it writes a throwaway injector to prove readers follow '
                                     'moved code',
}


def _injector_path_builds(text, rel):
    """Lines where `rel` builds a path to build_campaign.py: an open() or os.path.join() with
    that name as a literal argument. AST, so a comment or docstring naming the file is free."""
    hits = []
    for node in ast.walk(ast.parse(text, rel)):
        if not isinstance(node, ast.Call):
            continue
        fn = node.func
        name = fn.attr if isinstance(fn, ast.Attribute) else getattr(fn, 'id', None)
        if name in ('open', 'join') and any(
                isinstance(a, ast.Constant) and isinstance(a.value, str)
                and a.value.endswith('build_campaign.py') for a in node.args):
            hits.append(node.lineno)
    return hits


def check_injector_source_has_one_reader(fail, sources=None):
    """Nothing reads the injector's source by opening build_campaign.py (#389)."""
    if sources is None:
        sources = {}
        for path in sorted(glob.glob(os.path.join(REPO, 'tools', '**', '*.py'), recursive=True)):
            with open(path, encoding='utf-8') as fh:
                sources[os.path.relpath(path, REPO).replace(os.sep, '/')] = fh.read()
    for rel, text in sorted(sources.items()):
        try:
            hits = _injector_path_builds(text, rel)
        except SyntaxError:
            continue                              # check_python_compiles owns this
        if rel in INJECTOR_PATH_NAMERS:
            if not hits:
                fail.append('INJECTOR_PATH_NAMERS excuses %s (%s), and it no longer builds a '
                            'path to build_campaign.py -- drop the entry, or it excuses the '
                            'next reader for a reason that stopped being true'
                            % (rel, INJECTOR_PATH_NAMERS[rel]))
            continue
        for line in hits:
            fail.append('%s:%d builds a path to build_campaign.py. Read the injector through '
                        '`inject.source` (injector_source / def_source / defs_source) -- #389 '
                        'moves code out of that file, and a reader of the old path goes quiet '
                        'rather than failing. A file that RUNS it names why in '
                        'INJECTOR_PATH_NAMERS.' % (rel, line))
    return fail


GATE_CHAPTER_WINDOW = 2


def _gate_window_violations(boot_slots, hosted, window=GATE_CHAPTER_WINDOW):
    """Gate scenarios that belong to a chapter which has aged out of the window.

    `boot_slots` is {scenario -> the host slot its ROM configuration boots into}, or None
    for one that belongs to no chapter (the controller contract, the sandbox). The window
    is the last `window` entries of the host registry, so HOSTING a chapter is what ages
    the oldest one out -- there is no list of allowed chapters to remember to edit.

    The spine never ages: the prologue slot carries the ch00/ch01 scenarios every later
    chapter still chains from.
    """
    if not hosted:
        return []
    allowed = {None, hosted[0].host_index}
    allowed.update(h.host_index for h in hosted[-window:])
    by_slot = dict((h.host_index, h.name) for h in hosted)
    problems = []
    for name in sorted(boot_slots):
        slot = boot_slots[name]
        if slot in allowed:
            continue
        chapter = by_slot.get(slot)
        where = ('`make matrix SUITE=%s`' % chapter) if chapter else "that chapter's own suite"
        problems.append(
            'gate: %s belongs to %s, which is behind the gate window (the spine plus the '
            'last %d hosted chapters, now %s) -- move it to %s. Nothing is deleted; the '
            'depth stays in the suite and still runs in the `--all` sweep (decisions.md -> '
            'the gate is the spine plus the last two chapters)'
            % (name, chapter or 'host slot %s' % slot, window,
               ' + '.join(h.name for h in hosted[-window:]), where))
    return problems


def check_gate_chapter_window(fail):
    """The merge gate must not accumulate chapters (#302)."""
    sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
    try:
        import matrix as mx
        from inject import hosts
    except ImportError as exc:                          # covered by check_playtest_matrix
        fail.append('gate window: cannot import the matrix (%s)' % exc)
        return
    m = mx.Manifest.load()
    slots = mx._host_slots()
    boots = dict((n, mx._boot_slot(m.resolve(n), slots)) for n in m.select(suite='gate'))
    fail.extend(_gate_window_violations(boots, hosts.hosted_chapters()))


# A row in a chapter Lua chunk: `{ id = "boat-east", x = 17, y = 12, doorX = 17, ... }`.
# Only rows keyed by `id` are in scope. ch05.lua's reliquaries carry no literal tile at all:
# they read CAMPAIGN.VILLAGES, which gen_symbols builds from the chapter YAML.
_LUA_ROW = re.compile(r'\{[^{}]*\bid\s*=\s*"([^"]+)"[^{}]*\}')
# NB the hex branch comes FIRST: Python's alternation is ordered, so `-?\d+` would match the
# leading `0` of `0x11` and the field would silently read as 0.
_LUA_FIELD = re.compile(r'\b(\w+)\s*=\s*(0x[0-9A-Fa-f]+|-?\d+)')


def _chapter_lua_coords(doc):
    """{id: {'xy': (x, y), 'door': (x, y) or None, 'fuse': turn or None}} for everything a
    chapter YAML places."""
    import chapter_schema
    out = {}
    for boat in (doc.get('rescue_boats') or ()):
        if boat.get('id') and _int_pair(boat.get('tile')):
            door = boat.get('door')
            out[boat['id']] = {'xy': tuple(boat['tile']),
                               'door': tuple(door) if _int_pair(door) else None,
                               'fuse': boat.get('declared_fuse')}
    for enemy in (doc.get('enemy_units') or ()):
        spots = chapter_schema.entry_tiles(enemy)
        if enemy.get('id') and spots and _int_pair(spots[0]):
            out[enemy['id']] = {'xy': tuple(spots[0]), 'door': None, 'fuse': None}
    for village in (doc.get('villages') or ()):
        if village.get('id') and _int_pair(village.get('tile')):
            out[village['id']] = {'xy': tuple(village['tile']), 'door': None, 'fuse': None}
    return out


def _chapter_lua_fact_violations(rel, text, chapter_rel, doc):
    """A chapter Lua chunk's coordinates, and a hull's fuse, must be the chapter YAML's own.

    A chunk restates what the YAML declares -- ch06.lua carries both hulls' pocket cells and
    both pocket DOORS, and ch06clock's verdict is that a melee attacker stands on one of those
    doors. A stale coordinate there does not crash: it produces a scenario that runs, reads
    the wrong cell, and FAILs blaming the engine for a constant nobody updated. Same failure
    `check_declared_cases` stops for a `visit` step's tile, one file over.
    """
    placed = _chapter_lua_coords(doc)
    problems = []
    for row in _LUA_ROW.finditer(text):
        body = row.group(0)
        uid = row.group(1)
        fields = dict((k, int(v, 0)) for k, v in _LUA_FIELD.findall(body))
        if 'x' not in fields or 'y' not in fields:
            continue
        want = placed.get(uid)
        if want is None:
            problems.append(
                '%s places %r at (%d,%d), and %s declares nothing by that id -- a chapter '
                'chunk that names a unit the chapter does not field cannot be found at run '
                'time, so the scenario fails at its precondition'
                % (rel, uid, fields['x'], fields['y'], chapter_rel))
            continue
        if (fields['x'], fields['y']) != want['xy']:
            problems.append(
                '%s puts %r at (%d,%d); %s declares (%d,%d). The Lua is not the authority'
                % (rel, uid, fields['x'], fields['y'], chapter_rel, want['xy'][0],
                   want['xy'][1]))
        if 'doorX' in fields and 'doorY' in fields:
            got = (fields['doorX'], fields['doorY'])
            if want['door'] is None:
                problems.append('%s gives %r a door at (%d,%d); %s declares none'
                                % (rel, uid, got[0], got[1], chapter_rel))
            elif got != want['door']:
                problems.append(
                    '%s puts %r\'s door at (%d,%d); %s declares (%d,%d). The door is the one '
                    'ground cell the pocket can be attacked from, and it IS the verdict'
                    % (rel, uid, got[0], got[1], chapter_rel, want['door'][0],
                       want['door'][1]))
        if 'sinks_on' in fields and fields['sinks_on'] != want['fuse']:
            problems.append(
                '%s logs %r against sinks_on = %d; %s declares declared_fuse %s. A run is '
                'read against this number, so a stale copy reports every run as a missed fuse'
                % (rel, uid, fields['sinks_on'], chapter_rel, want['fuse']))
    return problems


def check_chapter_lua_facts(fail):
    """Every `tools/playtest/chNN.lua` agrees with the chapter YAML it speaks for (#26)."""
    docs = {}
    for rel, d in _chapters():
        docs[os.path.basename(rel).split('-')[0]] = (rel, d)
    for path in sorted(glob.glob(os.path.join(REPO, 'tools/playtest/ch*.lua'))):
        rel = os.path.relpath(path, REPO)
        short = os.path.basename(path).split('.')[0]
        if short not in docs:
            continue                        # ch02check.lua and friends speak for no chapter
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
        chapter_rel, doc = docs[short]
        fail.extend(_chapter_lua_fact_violations(rel, text, chapter_rel, doc))


# The ACTION byte that cannot target a rescue target. AI_A_08 is the one ch06 spends
# (`repoint_boat_safe_ai_list`), and it is the ONLY one that licenses a unit here.
#
# AI_A_07 deliberately is NOT in this tuple, though it has the same shape. Both run the
# standard offensive action through `AiIsUnitEnemyAndNotInScrList`, so both refuse to swing at
# whatever their list names -- but the LISTS are different and each names one thing. AI_A_07's
# is repointed at ch05's escort (`repoint_escort_safe_ai_list`), never at a boat pid, so a
# ch06 unit carrying `{0x7, ...}` refuses to attack Basil and sinks the hull happily. Treating
# the two as interchangeable made this gate accept exactly that unit as proven safe.
RESCUE_SAFE_ACTIONS = (0x08,)


def _rescue_target_violations(short, reachers, pursuers):
    """Every unit that can reach a rescue target without being licensed to.

    `reachers` is [(enemy id, its 4 AI bytes)] for units that can attack a hull; `pursuers` is
    the ids the chapter DECLARES as its clock. A chapter with rescue targets has costed exactly
    those, and anything else reaching one is a mob it did not plan for -- ch06 shipped four, and
    a hull tuned as a one-pursuer fuse sank on turn 4 instead of 7 (#26).

    Two ways to be legitimate, and the finding names both: be the declared clock, or carry an
    ACTION byte that cannot target the hull at all.
    """
    out = []
    for uid, ai in reachers:
        if uid in pursuers or (ai and ai[0] in RESCUE_SAFE_ACTIONS):
            continue
        out.append(
            '%s: %r can attack a rescue target but is neither a declared pursuer nor carries '
            'a do-not-attack ACTION byte. Vanilla protects its rescue targets with TERRAIN no '
            'striker can cross; where our map cannot, the unit needs an `ai_override` to '
            'AI_A_08 (0x8) -- or the chapter must declare it a pursuer and cost its clock'
            % (short, uid))
    return out


def _documented_tileset_violations(rel, d, effective):
    """The chapter YAML's `map.tileset` must name the tileset the BUILD will actually use.

    Nothing in the build reads this field -- `_register_chapter_map` resolves the tileset
    from the map's sidecar JSON via `inject.maps.map_tileset` -- so it is documentation,
    and documentation nothing reads is documentation free to rot. It very nearly did: the
    first fix for ch00-ch02's `KeyError: 'tileset'` promoted this field to the preview's
    source of truth, which would have let an edit here render a confident picture of a
    tileset the cartridge never loads. The field stays, and stays honest, by being CHECKED
    against the effective answer rather than trusted as one."""
    documented = ((d.get('map') or {}).get('tileset'))
    if documented is None or documented == effective:
        return []
    return ['%s: map.tileset documents %r but the build compiles this map as %r (its '
            'sidecar JSON, via inject.maps.map_tileset) -- fix whichever is stale'
            % (rel, documented, effective)]


def _chapter_sidecar(rel, d):
    """Absolute path to the compiled map's sidecar JSON for one chapter, or None when the
    chapter declares no map at all.

    `splitext`, never `.replace('.mar', '.json')`: ch07/ch08 declare `.tmx` map files, which
    that replace silently no-ops on, handing an unchanged `.tmx` path straight to
    `json.load`. Nothing has one on disk today, so it was a latent crash -- and until #372
    it would have taken the whole drift guard down with it. The whole declared `map.file` is
    joined too, rather than its basename, so
    a path with a subdirectory in it resolves instead of quietly losing the directory."""
    mapfile = ((d.get('map') or {}).get('file'))
    if not mapfile:
        return None
    campaign = rel.split(os.sep)[1]
    return os.path.join(REPO, 'campaigns', campaign, os.path.splitext(mapfile)[0] + '.json')


def check_documented_tileset(fail):
    """#26: a chapter's documented `map.tileset` agrees with the one the build resolves."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        import inject.maps
    except SKIP_IMPORT_ERRORS as exc:   # Pillow absent / no submodule on the `checks` job
        _skip_covered_elsewhere('check_documented_tileset', exc)
        return
    import json
    for rel, d in _chapters():
        sidecar = _chapter_sidecar(rel, d)
        if not sidecar or not os.path.exists(sidecar):
            continue              # a planned chapter with no compiled map yet
        try:
            with open(sidecar, encoding='utf-8') as f:
                effective = inject.maps.map_tileset(json.load(f))
        except (ValueError, OSError) as exc:
            # `run_checks` would now contain a raised JSONDecodeError to this check
            # (#372), but "check_documented_tileset could not run" does not say WHICH
            # sidecar. Caught here, the drift names the file that has to be fixed.
            fail.append('%s: map sidecar %s is unreadable (%s: %s)'
                        % (rel, os.path.relpath(sidecar, REPO), type(exc).__name__, exc))
            continue
        fail.extend(_documented_tileset_violations(rel, d, effective))


# --- the three routes to a chapter's map sidecar (#373) ---------------------------------
# Which sidecar JSON belongs to a chapter is answered in three places, by three different
# routes: this gate derives it from the YAML's `map.file`; the BUILD gets its stem from the
# `CHxx_LAYOUT` constants and never reads `map.file` at all; the PREVIEW takes
# `basename(map.file)` against its own campaign root. They agree today, and nothing made them.
#
# Everything below is read from SOURCE and pyyaml, deliberately. This runs on the CI `checks`
# job, which installs pyyaml and nothing else and checks out NO submodule -- so `import
# build_campaign` (Pillow at module scope) and `import map_placement_preview` (which opens the
# decomp's terrains.h at module scope) both fail there. `check_hosted_chapters_declared` states
# the same rule for the same reason. A guard that cannot run on the only job that runs
# `check.py` is not a guard.
_REGISTER_CHAPTER_MAP = re.compile(r'_register_chapter_map\(\s*\w+,\s*([A-Z][A-Z0-9_]*)')
_LAYOUT_CONST = re.compile(r"^((?:CH\d+|PROLOGUE)_LAYOUT)\s*=\s*\(\s*'[^']*',\s*'([^']+)'",
                           re.M)
_PREVIEW_CAMPAIGN = re.compile(r"^CAMPAIGN\s*=\s*os\.path\.join\(ROOT,\s*'([^']+)'\)", re.M)
_PREVIEW_MAPS = re.compile(r"^MAPS\s*=\s*os\.path\.join\(CAMPAIGN,\s*'([^']+)'\)", re.M)


def _build_registered_layouts(text):
    """{injector name: layout CONSTANT name} for every chapter map the build registers.

    Read from the injector's SOURCE, so a newly hosted chapter joins this gate the moment its
    injector registers a map -- a hand-kept table
    here would be a fourth place to disagree about the same fact. Matched per injector BODY
    rather than across the file, so a call cannot be attributed to whatever `def` preceded it,
    and on the LAYOUT argument rather than the caller's local variable name, because renaming
    a local is a refactor and must not empty this gate.
    """
    out = {}
    for m in re.finditer(r'^def (inject_\w+)\(.*?(?=^def |\Z)', text, re.M | re.S):
        hit = _REGISTER_CHAPTER_MAP.search(m.group(0))
        if hit:
            out[m.group(1)] = hit.group(1)
    return out


def _chapter_of_injector(name):
    """`inject_ch04` -> `ch04`; the prologue is ch00. None = a shape to be TAUGHT, not skipped."""
    if name == 'inject_prologue':
        return 'ch00'
    m = re.fullmatch(r'inject_(ch\d\d)', name)
    return m.group(1) if m else None


def _sidecar_routes(build_src, preview_src, chapters, hosted, build_defs=None):
    """One row per chapter, plus rows for anything that belongs to no chapter.

    A row is `{'short', 'rel', 'routes', 'problems', 'note'}`. `routes` maps a route name to
    the sidecar path it resolves; a route missing from it has nothing to say about this chapter.
    `problems` carries `(kind, text)` pairs -- structured, so the caller never has to sniff
    prose to tell a violation from a note. `note` is the benign reason a route is absent.

    `hosted` is the authoritative list of chapters this build hosts (`inject.hosts`), and it is
    the floor that keeps this guard from going blind: a HOSTED chapter owes all three routes, so
    a pattern that stops matching, or an id that stops lining up, becomes loud instead of
    degrading every chapter to the legitimate "painted but not hosted yet" skip.
    """
    rows = []
    want = {('ch00' if h == 'prologue' else h) for h in hosted}
    # The registration walk goes function by function (`^def ...(?=^def )`), so it is fed the
    # functions-only view when there is one: over whole files an injector that is the last
    # function of its module would run on into the next module (ADR 0297).
    layouts = _build_registered_layouts(build_src if build_defs is None else build_defs)
    stems = dict(_LAYOUT_CONST.findall(build_src))

    if not layouts:
        rows.append({'short': None, 'rel': None, 'routes': {}, 'note': '', 'problems': [
            ('build-unreadable',
             'no chapter map registration is recognisable in the injector -- '
             '_REGISTER_CHAPTER_MAP no longer matches how the build registers a map, so this '
             'gate would compare nothing and pass')]})

    campaign_root = _PREVIEW_CAMPAIGN.search(preview_src)
    maps_leaf = _PREVIEW_MAPS.search(preview_src)
    preview_maps = (os.path.join(REPO, campaign_root.group(1), maps_leaf.group(1))
                    if campaign_root and maps_leaf else None)
    if preview_maps is None:
        rows.append({'short': None, 'rel': None, 'routes': {}, 'note': '', 'problems': [
            ('preview-unreadable',
             'cannot read map_placement_preview\'s own maps root from its source, so the '
             'preview route -- the one that exists to catch that hardcoded campaign root -- '
             'cannot be compared')]})

    by_chapter, claimed = {}, set()
    for injector, const in sorted(layouts.items()):
        short = _chapter_of_injector(injector)
        if short is None:
            rows.append({'short': None, 'rel': None, 'routes': {}, 'note': '', 'problems': [
                ('unattributable',
                 '%s registers a chapter map through %s, and this guard cannot tell which '
                 'chapter it belongs to -- teach _chapter_of_injector the new name'
                 % (injector, const))]})
        else:
            by_chapter[short] = (injector, const)

    for rel, d in chapters:
        short = str(d.get('id', '')).split('-')[0]
        mapfile = ((d.get('map') or {}).get('file'))
        routes, problems, notes = {}, [], []
        gate = _chapter_sidecar(rel, d)
        if gate:
            routes['gate'] = gate
            if preview_maps:
                routes['preview'] = os.path.join(
                    preview_maps, os.path.splitext(os.path.basename(mapfile))[0] + '.json')
        else:
            notes.append('declares no map')

        injector, const = by_chapter.get(short, (None, None))
        if injector is None:
            notes.append('no injector registers a map for it (painted but not hosted yet)')
        else:
            claimed.add(short)
            if const not in stems:
                problems.append(('undefined-layout',
                                 '%s registers %s, which build_campaign does not define'
                                 % (injector, const)))
            else:
                campaign = rel.split(os.sep)[1]
                routes['build'] = os.path.join(REPO, 'campaigns', campaign, 'maps',
                                               stems[const] + '.json')

        if short in want:
            for name in ('gate', 'build', 'preview'):
                if name not in routes:
                    problems.append(('hosted-route-missing',
                                     '%s is HOSTED but has no %s route (%s)'
                                     % (short, name, '; '.join(notes) or 'route unresolved')))
        if len(set(routes.values())) > 1:
            named = ', '.join('%s -> %s' % (name, os.path.relpath(path, REPO))
                              for name, path in sorted(routes.items()))
            problems.append(('disagree',
                             '%s: the routes to its map sidecar disagree (%s) -- the gate would '
                             'grade a file the cartridge never loads' % (short, named)))
        rows.append({'short': short, 'rel': rel, 'routes': routes,
                     'note': '; '.join(notes), 'problems': problems})

    for short in sorted(want - claimed):
        rows.append({'short': short, 'rel': None, 'routes': {}, 'note': '', 'problems': [
            ('hosted-unmatched',
             '%s is HOSTED and its registered map belongs to no chapter YAML -- an id that '
             'stopped lining up reads as "not hosted yet" and silently drops out' % short)]})

    for short in sorted(set(by_chapter) - claimed):
        rows.append({'short': None, 'rel': None, 'routes': {}, 'note': '', 'problems': [
            ('orphan-registration',
             '%s registers a map for %s, and no chapter YAML has that id'
             % (by_chapter[short][0], short))]})
    return rows


def _sidecar_route_violations(rows):
    """Every structured problem the rows carry, in the order they were found."""
    return [text for row in rows for _, text in row['problems']]


def check_map_sidecar_routes_agree(fail):
    """The gate, the build and the preview locate a chapter's sidecar at the SAME file (#373).

    Prefer a guard that they agree over making one of them authoritative: #371's first attempt
    at the tileset bug picked the wrong winner (the YAML) and would have shipped a preview of a
    tileset the game never loads. Right answers for a wrong reason are only visible when
    something compares the two.
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        from inject import hosts
    except Exception as exc:                      # pragma: no cover - import guard
        fail.append('inject.hosts does not import, so the hosted-chapter floor for the sidecar '
                    'routes is unknown: %s' % exc)
        return
    finally:
        sys.path.remove(os.path.join(REPO, 'tools'))
    with open(os.path.join(REPO, 'tools', 'map_placement_preview.py'), encoding='utf-8') as f:
        sources = [_injector().injector_source(), f.read()]
    fail.extend(_sidecar_route_violations(_sidecar_routes(
        sources[0], sources[1], list(_chapters()),
        [h.name for h in hosts.hosted_chapters()], build_defs=_injector().defs_source())))


def check_rescue_targets(fail):
    """A chapter's rescue targets are reachable only by units it declared (#26)."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        import difficulty
        import map_placement_preview as pp
        import chapter_status as cs
    except SKIP_IMPORT_ERRORS as exc:   # Pillow / submodule absent on the `checks` job
        _skip_covered_elsewhere('check_rescue_targets', exc)
        return
    for rel, doc in _chapters():
        boats = doc.get('rescue_boats') or []
        if not boats:
            continue
        short = str(doc.get('id', '')).split('-')[0]
        try:
            terrain = pp.terrain_grid(doc)
        except pp.MapNotCompiled as exc:
            # ASKED, not guessed. Two earlier versions of this guard re-derived the reader's
            # preconditions here -- by exception type, then by testing for the sidecar -- and
            # both drifted from what `load_map` actually opens. The reader owns the question.
            print('check_rescue_targets: skipping %s (%s)' % (short, exc))
            continue
        except Exception as exc:    # noqa: BLE001
            # The map is compiled, so ANY failure reading it is a real problem. Both obvious
            # handlings are wrong: swallowing it skips a hard gate silently, and letting it
            # propagate loses the chapter's name and the chapters behind it in the loop
            # (#372 contains the crash to this check, but it reports the CHECK, not the map).
            # Report it as drift -- attributed, no traceback, rest of the run intact.
            fail.append('%s: rescue-target gate could not read the map (%s: %s) -- this gate '
                        'did not run for this chapter' % (short, type(exc).__name__, exc))
            continue
        hulls = [tuple(b['tile']) for b in boats]
        pursuers = {p['id'] for p in (doc.get('rescue_pursuers') or [])}
        try:
            reachers = pp.units_reaching(doc, terrain, hulls)
        except Exception as exc:    # noqa: BLE001 -- an ungrounded roster entry (no donor/
            # ai_override, a normal mid-draft state -- #369 widened `units_reaching` to every
            # enemy entry, so a wave authored ahead of its AI can reach here) is #335's
            # business, not this gate's.
            print('check_rescue_targets: skipping %s (%s)' % (short, exc))
            continue
        fail.extend(_rescue_target_violations(short, reachers, pursuers))


def _fuse_forecast_findings(chapter, rows=None):
    """Advisory findings for one chapter's rescue clock (#367).

    Two things the fuse-forecast model can say that `check_rescue_targets` cannot -- that
    guard proves nothing UNDECLARED can attack a hull; this asks whether the DECLARED clock
    actually gets there:

      * every `rescue_pursuers:` id should reach a firing cell for AT LEAST ONE of the
        chapter's `rescue_boats` (mirroring `check_rescue_targets`'s own "any hull"
        reading -- a chapter does not wire which pursuer clocks which boat, only that each
        declared pursuer is somebody's clock);
      * a boat's optional `declared_fuse:` (its median sink turn; ch06 declares both) should
        fall inside the forecast band of whatever pursuer reaches it.

    `rows` is `rescue_forecast.chapter_forecast(chapter)`'s output, threaded in for
    testability; the caller computes it once per chapter and passes it here.
    """
    findings = []
    for pursuer in chapter.get('rescue_pursuers') or []:
        pid = pursuer['id']
        mine = [r for r in (rows or []) if r.enemy_id == pid]
        if mine and not any(r.arrival_turn is not None for r in mine):
            findings.append(
                '%s: declared a rescue_pursuer but never strikes any rescue target -- it '
                'cannot reach one, spares them, or engages another first -- so its fuse '
                'describes a unit that never arrives' % pid)
    for boat in chapter.get('rescue_boats') or []:
        declared = boat.get('declared_fuse')
        if declared is None:
            continue
        # `sink_low is not None` too: `pursuer_forecast` returns a row with `arrival_turn`
        # SET but every sink field None when the attacker reaches a firing cell yet deals
        # no true damage there (0 hit chance, 0 damage). Comparing `None <= declared`
        # crashes the very guard whose whole contract is that it never fails the build.
        reaching = [r for r in (rows or [])
                   if r.boat_id == boat['id'] and r.arrival_turn is not None
                   and r.sink_low is not None]
        if not reaching:
            continue                  # already reported above, once, by the pursuer loop
        if not any(r.sink_low <= declared <= r.sink_high for r in reaching):
            findings.append(
                '%s: declared_fuse %s falls outside every reaching pursuer\'s forecast '
                'band (%s)' % (boat['id'], declared,
                              ', '.join('%s %s-%s' % (r.enemy_id, r.sink_low, r.sink_high)
                                        for r in reaching)))
    return findings


def check_rescue_fuse_forecast(fail):
    """ADVISORY, not a gate (#367): does a chapter's DECLARED rescue clock actually reach
    its target, and does a declared fuse sit inside the forecast band.

    Deliberately never appends to `fail`: a fuse is a distribution (ADR 0270), and ch06's
    clock is parked until #430 has re-measured it (#26). Both ch06 pursuers reach their hull
    on turn 2 (`danger_map`, ADR 0312), so today this prints nothing for ch06."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        import rescue_forecast as rf
    except SKIP_IMPORT_ERRORS as exc:   # Pillow / submodule absent on the `checks` job
        _skip_covered_elsewhere('check_rescue_fuse_forecast', exc)
        return
    for rel, doc in _chapters():
        if not (doc.get('rescue_boats') and doc.get('rescue_pursuers')):
            continue
        short = str(doc.get('id', '')).split('-')[0]
        try:
            rows = rf.chapter_forecast(doc)
        except Exception as exc:    # noqa: BLE001 -- an unbuilt map is not this gate's business
            print('check_rescue_fuse_forecast: skipping %s (%s)' % (short, exc))
            continue
        for finding in _fuse_forecast_findings(doc, rows):
            print('check_rescue_fuse_forecast: %s: %s' % (short, finding))


def _re_local_git_env(text, name):
    """True if `name` is bound to git_env() in this file -- `env = git_env()` then `env=env`."""
    import re as _re
    return _re.search(r'^\s*%s\s*=\s*git_env\(\)' % _re.escape(name), text, _re.M)


def check_decomp_git_calls_strip_the_env(fail, sources=None):
    """Guard: every `git -C DECOMP ...` subprocess must pass env=, to drop inherited GIT_*.

    Git EXPORTS GIT_DIR/GIT_INDEX_FILE to a hook, and an explicit GIT_DIR BEATS `-C`. So inside
    the pre-commit hook a `git -C fireemblem8u show HEAD:...` resolves against the superproject
    and exits 128. `vanilla_decomp_text` learned that once and stripped the env inline; the
    lesson did not propagate. Three separate inline copies of the same dict existed, and the one
    site that lacked it -- `chapter_label_constants`, the same `show HEAD:` call -- made the hook
    UNPASSABLE from a worktree: 12 test errors that appear only under `git commit`, never when
    you run the tests yourself (#353). A lesson living in three copies is a lesson waiting to be
    missed in a fourth place; `inject.decomp.git_env()` is now the single one, and this pins it.
    """
    # EVERY python file under tools/, not a hand-kept list: the whole failure mode here is a
    # call site nobody remembered. gen_chapter_title.py and test_winter_forest_backfill.py were
    # both invisible to the first cut, which is exactly the drift this is supposed to stop.
    if sources is None:
        targets = []
        for base, _dirs, files in os.walk(os.path.join(REPO, 'tools')):
            for name in sorted(files):
                if name.endswith('.py'):
                    targets.append(os.path.relpath(os.path.join(base, name), REPO))
        targets.sort()
    else:
        targets = sources
    seen = 0
    for rel in targets:
        path = os.path.join(REPO, rel)
        if not os.path.exists(path):
            continue
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
        try:
            tree = ast.parse(text, rel)
        except SyntaxError as exc:
            # Report; do NOT traceback. #372 would contain the crash to this check, but
            # it would still cost every remaining file's scan, and the report has to name
            # the file that will not parse.
            fail.append('%s does not parse, so it cannot be checked: %s' % (rel, exc))
            continue
        for node in ast.walk(tree):
            if not isinstance(node, ast.Call) or not node.args:
                continue
            first = node.args[0]
            parts = first.elts if isinstance(first, (ast.List, ast.Tuple)) else []
            if isinstance(first, ast.BinOp) and isinstance(first.left, (ast.List, ast.Tuple)):
                parts = first.left.elts
            lits = [p.value for p in parts[:3]
                    if isinstance(p, ast.Constant) and isinstance(p.value, str)]
            names = [p.id for p in parts[:3] if isinstance(p, ast.Name)]
            if lits[:2] != ['git', '-C'] or 'DECOMP' not in names:
                continue
            seen += 1
            env_kw = next((kw for kw in node.keywords if kw.arg == 'env'), None)
            # Demand the env expression BE git_env() -- either the call itself, or a local
            # bound to it. Anything else passes: env=os.environ.copy() (a Call, so an
            # `is this an Attribute` test misses it), or a file's own inline dict, which is how
            # gen_chapter_title.py shipped a strip missing GIT_COMMON_DIR / GIT_NAMESPACE /
            # GIT_ALTERNATE_OBJECT_DIRECTORIES and half-worked. A file-scoped `'git_env' in
            # text` was the first attempt and let every new call in build_campaign.py through
            # (#357 review, second round).
            def _is_git_env(expr):
                if isinstance(expr, ast.Call):
                    fn = expr.func
                    return (getattr(fn, 'id', None) == 'git_env'
                            or getattr(fn, 'attr', None) == 'git_env')
                if isinstance(expr, ast.Name):      # local bound to git_env() nearby
                    return bool(_re_local_git_env(text, expr.id))
                return False

            if env_kw is None or not _is_git_env(env_kw.value):
                fail.append(
                    '%s:%d runs `git -C DECOMP` without env=git_env() -- inside a commit hook '
                    'the inherited GIT_DIR overrides -C, so it resolves against the '
                    'SUPERPROJECT and exits 128. env=os.environ (or a .copy(), or a private '
                    'inline strip) is not a fix. Pass env=git_env() (inject.decomp).'
                    % (rel, node.lineno))
    if not seen:
        fail.append('check_decomp_git_calls_strip_the_env: found NO `git -C DECOMP` call, so '
                    'the scan is broken -- there are several.')
    return fail


def check_no_shadowed_definitions(fail, sources=None):
    """Guard: no module may define the same top-level name twice.

    Python takes the LAST definition and says nothing, so a duplicate is invisible: the file
    reads correctly, the tests import the survivor, and edits to the other copy do nothing at
    all. That is how two guards in this very file were quietly disabled on 2026-09-02 -- an
    edit landed on the first copy while the second, stale one was what actually ran, and the
    only symptom was a test asserting on `inspect.getsource` that "impossibly" failed.

    Same family as the ADR above: a thing that stops working while everything stays green.
    """
    targets = sources
    if targets is None:
        targets = []
        for base, _dirs, files in os.walk(os.path.join(REPO, 'tools')):
            for name in sorted(files):
                if name.endswith('.py'):
                    targets.append(os.path.relpath(os.path.join(base, name), REPO))
        targets.sort()
    for rel in targets:
        path = os.path.join(REPO, rel)
        if not os.path.exists(path):
            continue
        with open(path, encoding='utf-8') as fh:
            try:
                tree = ast.parse(fh.read(), rel)
            except SyntaxError as exc:
                fail.append('%s does not parse: %s' % (rel, exc))
                continue
        seen = {}
        for node in tree.body:
            if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                continue
            if node.name in seen:
                fail.append(
                    '%s defines %s twice (lines %d and %d) -- Python keeps the LAST one and '
                    'says nothing, so the earlier copy is dead code and any edit to it is '
                    'silently discarded. Delete the stale one.'
                    % (rel, node.name, seen[node.name], node.lineno))
            seen[node.name] = node.lineno
    return fail


_CHAPTER_JOB_RE = re.compile(r'^_?(?:prologue|ch\d+)_(\w+)$')
_CHAIN_COPY_RE = re.compile(r'^chain_(?:prologue|ch\d+)_to_ch\d+$')


def check_no_chapter_copies_of_shared_jobs(fail):
    """Guard: a chapter injector never re-declares a job the shared modules own (#479, ADR 0340).

    ch04-ch06 each wrote the same jobs under a chapter prefix -- `chNN_enemy_rows`,
    `chNN_location_events`, `chain_chNN_to_chMM` -- because copying the last chapter was the
    shortest path to the next one. The copies drift (ch04's emitter honoured per-body `levels:`
    and ch05's and ch06's silently did not), and each new chapter adds one more. So a name
    `chNN_<job>` (or `_chNN_<job>`) defined or bound at the top of `tools/inject/chapters/*.py`
    fails when a shared `tools/inject/*.py` module defines a public `<job>`, and so does any
    `chain_chNN_to_chMM`, which `inject.hosting.chain` makes. A chapter keeps a real difference
    by NAMING it (`ch06_messie_gather` calls `gather_cast`), not by restating the job.

    AST only, so it runs on the lean `checks` job.
    """
    inject_dir = os.path.join(REPO, 'tools', 'inject')

    def top_level(path):
        with open(path, encoding='utf-8') as fh:
            tree = ast.parse(fh.read(), path)
        for node in tree.body:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
                yield node.name, node.lineno
            elif isinstance(node, ast.Assign):
                for target in node.targets:
                    if isinstance(target, ast.Name):
                        yield target.id, node.lineno

    shared = {}
    for name in sorted(os.listdir(inject_dir)):
        if name.endswith('.py'):
            path = os.path.join(inject_dir, name)
            with open(path, encoding='utf-8') as fh:
                tree = ast.parse(fh.read(), path)
            for node in tree.body:
                if (isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef))
                        and not node.name.startswith('_')):
                    shared.setdefault(node.name, name)
    chapters = os.path.join(inject_dir, 'chapters')
    for name in sorted(os.listdir(chapters)):
        if not name.endswith('.py'):
            continue
        rel = 'tools/inject/chapters/' + name
        for symbol, line in top_level(os.path.join(chapters, name)):
            job = _CHAPTER_JOB_RE.match(symbol)
            if job and job.group(1) in shared:
                fail.append('%s:%d defines %s, a chapter copy of the shared %s (inject/%s) -- '
                            'call the shared one with this chapter\'s facts as parameters'
                            % (rel, line, symbol, job.group(1), shared[job.group(1)]))
            elif _CHAIN_COPY_RE.match(symbol):
                fail.append('%s:%d defines %s -- chain steps come from inject.hosting.chain(src, '
                            'dst) in inject/steps.py' % (rel, line, symbol))
    return fail


def check_rom_configs_reach_the_build(fail, matrix_text=None, makefile_text=None,
                                      sources=None):
    """Guard: a rom_config env var must reach EVERY registry that decides what got built.

    `matrix.yaml`'s rom_configs render onto the make line (`CH05BOOT=1 make ...`), and four
    separate places have to agree about that var. Miss one and the failure is silent:

      * the **Makefile** turns it into a `--flag`. Missing -> the config builds CANONICAL, and
        the scenario's verdict is about a ROM it never asked for.
      * **`_requested_flags`** stamps the built ROM. Missing -> a `--ch01-boot` build stamps
        itself `canonical`, so a canonical scenario is not refused against it (and burns the
        whole mGBA deadline), while a `rom: ch01boot` scenario is refused forever as "tree holds
        canonical" even right after the correct build. Found by review on #357.
      * **`probe_invalidation.FLAG_ARGS`** maps it back to the switch. Missing -> `KeyError` the
        moment a scenario uses the config.
      * **`_boots`**, for a `CH..BOOT` var: the mutual-exclusion list. Missing -> `CH01BOOT=1
        CH03BOOT=1` builds happily, boots ch03, and ships a ch01 whose opening was stripped.

    Four registries for one fact is the shape that keeps costing us; until they are one thing,
    this check is what keeps them equal.
    """
    import re as _re
    matrix = os.path.join(REPO, 'tools', 'playtest', 'matrix.yaml')
    if matrix_text is None:
        if not os.path.exists(matrix):
            fail.append('check_rom_configs_reach_the_build: matrix.yaml is missing')
            return fail
        with open(matrix, encoding='utf-8') as fh:
            matrix_text = fh.read()
    block = _re.search(r'^rom_configs:\n(.*?)(?=^\S|\Z)', matrix_text, _re.S | _re.M)
    if not block:
        fail.append('check_rom_configs_reach_the_build: no rom_configs block in matrix.yaml')
        return fail
    envs = set(_re.findall(r'^\s+([A-Z][A-Z0-9_]*):\s', block.group(1), _re.M))
    if not envs:
        fail.append('check_rom_configs_reach_the_build: rom_configs sets NO env var, so the '
                    'scan is broken -- there are several on main.')
        return fail

    def _read(rel, injected):
        if injected is not None:
            return injected
        path = os.path.join(REPO, rel)
        if not os.path.exists(path):
            return ''
        with open(path, encoding='utf-8') as fh:
            return fh.read()

    sources = sources or {}
    mk = _read('Makefile', makefile_text if makefile_text is not None else sources.get('Makefile'))
    bc = sources.get('build_campaign')
    if bc is None:
        bc = _injector().def_source('parse_args') or ''
    probe = _read('tools/probe_invalidation.py', sources.get('probe'))
    # A regex that stops matching must FAIL, not quietly skip its arm: three of the four
    # registry checks would then be disabled while the gate still prints "clean" -- the exact
    # silent-guard shape this function exists to stop (#357 review, second round).
    def _region(pattern, text, what, where):
        found = _re.search(pattern, text, _re.S)
        if not found:
            fail.append(
                'check_rom_configs_reach_the_build: cannot find %s in %s, so that registry is '
                'NOT being checked. It was renamed or reformatted -- fix this scan rather than '
                'letting it pass vacuously.' % (what, where))
            return None
        return found.group(1)

    stamp_text = _region(r'_requested_flags = \{(.*?)\}', bc, '_requested_flags',
                         'build_campaign.parse_args()')
    boots_text = _region(r'_boots = \[(.*?)\]', bc, '_boots', 'build_campaign.parse_args()')
    flag_text = _region(r'FLAG_ARGS = \{(.*?)\}', probe, 'FLAG_ARGS',
                        'probe_invalidation.py')
    if stamp_text is None or boots_text is None or flag_text is None:
        return fail

    for env in sorted(envs):
        if '$(%s)' % env not in mk:
            fail.append(
                'matrix.yaml rom_configs sets %s, but the Makefile never reads $(%s) -- so a '
                'scenario asking for that configuration silently builds CANONICAL and its '
                'verdict is about the wrong ROM. Add `$(if $(%s),--<flag>)` to the '
                'build_campaign line.' % (env, env, env))
        if "'%s'" % env not in stamp_text:
            fail.append(
                'matrix.yaml rom_configs sets %s, but build_campaign\'s _requested_flags does '
                'not stamp it -- so that build calls itself `canonical`, a canonical scenario '
                'is not refused against it, and a `rom:` scenario naming the config is refused '
                'forever. Add %s to _requested_flags.' % (env, env))
        if "'%s'" % env not in flag_text:
            fail.append(
                'matrix.yaml rom_configs sets %s, but probe_invalidation.FLAG_ARGS has no entry '
                '-- build_manifests KeyErrors as soon as a scenario uses that config.'
                % env)
        if _re.match(r'^CH\d\dBOOT$', env) and env.lower().replace(
                'boot', '-boot').replace('ch', '--ch') not in boots_text:
            fail.append(
                '%s is a fast boot but is not in build_campaign\'s _boots mutual-exclusion list '
                '-- two boots then build together, the later one wins New Game, and the other '
                'chapter ships with its opening stripped.' % env)
    return fail


def check_playtest_matrix(fail):
    """tools/playtest/matrix.yaml is the single source of "what does this scenario
    need" (ROM configuration, host chapter, checkpoint, timing) -- so it has to keep
    describing harness.lua. A scenario added to the harness without a manifest row
    would otherwise inherit the canonical/host-1 defaults silently and fail in mGBA
    for a reason that has nothing to do with the change under test (#231)."""
    sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
    try:
        import matrix as mx
    except ImportError as exc:
        fail.append('tools/playtest/matrix.py does not import (%s)' % exc)
        return
    try:
        m = mx.Manifest.load()
    except Exception as exc:                      # noqa: BLE001 -- report, don't crash the lint
        fail.append('tools/playtest/matrix.yaml does not load (%s)' % exc)
        return

    # A chapter-declared case (#314) has NO function in harness.lua by design: its body is
    # the chapter YAML's given/when/then and cases.lua runs it. A `lua:` case is the
    # exception and still must resolve to a real function -- that is the half of the old
    # pairing check worth keeping, and it now covers the chapter YAML too.
    try:
        sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
        import declared
        bodies = {c['name']: c for _s, c in declared.cases()}
    except Exception as exc:                      # noqa: BLE001 -- report, don't crash the lint
        fail.append('chapter-declared playtest cases do not load (%s)' % exc)
        bodies = {}
    declared_bodies = {n for n, c in bodies.items() if 'lua' not in c}
    # A row's `lua:` may bind a generic function instead of a same-named scenario (#531).
    # Read off the RESOLVED rows, so a hand-written matrix.yaml row's binding is held to the
    # same rules as a chapter case's.
    bound = {}
    for name in m.scenarios:
        try:
            entry = m.resolve(name).entry
        except mx.ManifestError:
            continue                              # reported by the resolve loop below
        if entry != name:
            bound[name] = entry

    harness = mx.harness_scenarios()
    funcs = mx.harness_functions_at()
    for name in sorted(harness - set(m.scenarios)):
        fail.append('harness.lua defines scenario %s with no matrix.yaml row' % name)
    for name, entry in sorted(bound.items()):
        if name in harness:
            fail.append('%s binds `lua: %s`, so scenarios.%s in harness.lua never runs -- '
                        'delete it' % (name, entry, name))
        if not mx.entry_defined(entry, harness, funcs):
            fail.append('%s names `lua: %s`, which is neither a scenario nor a parameterless '
                        'INSPECT function in harness.lua' % (name, entry))
    for name in sorted(set(m.scenarios) - harness - declared_bodies - set(bound)):
        if name in bodies:
            fail.append('%s: the chapter YAML names `lua: %s`, which harness.lua no longer '
                        'defines' % (name, bodies[name]['lua']))
        else:
            fail.append('matrix.yaml has a row for %s, which harness.lua no longer defines'
                        % name)

    for name in m.scenarios:
        if name not in harness and name not in bound:
            continue
        try:
            s = m.resolve(name)
        except mx.ManifestError as exc:
            fail.append('matrix.yaml: %s' % exc)
            continue
        # A checkpoint built under one ROM configuration is discarded as hash-stale by a
        # consumer running under another -- an invisible double cost, so pin the pair.
        if s.checkpoint and not s.dynamic_checkpoint:
            builder = s.checkpoint_builder
            if builder not in m.scenarios:
                fail.append('matrix.yaml: %s wants checkpoint %s but %s is not a scenario'
                            % (name, s.checkpoint, builder))
            elif m.resolve(builder).rom != s.rom:
                fail.append('matrix.yaml: %s (%s) and its builder %s (%s) disagree on the ROM'
                            % (name, s.rom, builder, m.resolve(builder).rom))

    for suite, members in sorted(m.suites.items()):
        if not members:
            fail.append('matrix.yaml: suite %s is empty' % suite)
        for name in members:
            if name not in m.scenarios:
                fail.append('matrix.yaml: suite %s names unknown scenario %s' % (suite, name))
                continue
            s = m.resolve(name)
            if s.kind == 'checkpoint':
                fail.append('matrix.yaml: suite %s names %s, a checkpoint builder'
                            % (suite, name))
            if s.rom == 'any':
                fail.append('matrix.yaml: suite %s names %s, which is chapter-generic '
                            'and has no ROM of its own' % (suite, name))
            if s.manual:
                fail.append('matrix.yaml: suite %s names %s, which needs manual setup'
                            % (suite, name))


# Functions in harness.lua that may hold a raw press() even though a verdict scenario can
# reach them. Each is a deliberate exception with its own reason -- NOT a backlog.
BLIND_PRESS_ALLOWED = {
    # press() itself, and the two places the contract is IMPLEMENTED. guardedInput is the
    # thing that re-observes, re-authorises and verifies; it has to press eventually.
    'press': 'the emulator primitive every guarded input is built on',
    'guardedInput': 'the guarded input itself -- this is where the contract presses',
    'awaitControllerState': 'traced, enumerated cancel while backing out of an unwanted state',
    # A save slot takes TWO confirms and SaveMenu_SaveSlotSelectLoop stays the idle callback
    # across both, so the first press has no state change to be verified against. Legality is
    # re-checked before every press and the loop stops on the OUTCOME (the prompt closing).
    'driveSaveSlot': 'two confirms with no distinguishing postcondition; verified on the outcome',
    # The fuzzer's whole purpose is unguarded, weighted-random input. Driving it through the
    # controller would mean it could only ever send inputs the controller already calls legal,
    # which is precisely the space a fuzzer exists to leave.
    'fuzzDrive': 'random input IS the scenario -- guarding it would defeat the fuzzer',
    # Capturing a battle anim means sitting in a loop that dismisses whatever quote boxes the
    # engine raises mid-combat. The press is NOT blind: it fires only when
    # ProcScr_BattleEventEngine is observed live, it is re-observed every iteration, and the
    # loop stops on the OUTCOME (combat ended, or the caller's doneFn). Same shape as
    # driveSaveSlot -- no distinguishing postcondition per press, verified on the outcome.
    'shootCombatFrames': 'observed-proc dismissal inside a combat capture; verified on the outcome',
    # Leaving a shop: B until gProcScr_Shop is gone, then B until the controller reads
    # player_map_idle. Each press is gated on that observation being re-read, and both loops
    # stop on the OUTCOME. The controller classifies no shop state, so guardedInput has no
    # legal action to authorise here. Listed when #531 made VISIT.* their own functions:
    # before that the body sat in shared text and this gate never looked at it.
    'VISIT.shop': 'observed-proc dismissal out of a shop; verified on the outcome (#531)',
}

# The call graph this gate scopes from lives in matrix.py (`harness_functions`/`reaches`),
# with the rest of the code that reads harness.lua -- the verdict cache keys on the same
# closure, and two answers to "what does this scenario depend on" is one answer too many.


def check_verdict_scenarios_are_guarded(fail):
    """A scenario that produces a VERDICT may not drive the UI with a raw press().

    A blind press cannot tell "the scene advanced" from "FE8 swallowed that input", so a
    green run from one is not evidence -- ch01win rode straight through the very Yes/No
    prompt that cost #232 three sessions, and passed. Every input a verdict scenario sends
    now goes through guardedInput: observed state -> enumerated legal action -> verified
    postcondition (#238).

    Scope comes from matrix.yaml's `kind`, never from the scenario NAME: recordsupply and
    recordunitlist are verdict scenarios despite the prefix, and recordunitlist is in the
    gate suite. Capture (`record`) and `diagnostic` scenarios are out -- blind input is
    harmless where nothing is asserted."""
    sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
    try:
        import matrix as mx
        m = mx.Manifest.load()
    except Exception:                             # noqa: BLE001 -- check_playtest_matrix reports it
        return
    funcs = mx.harness_functions_at()
    try:
        sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
        import declared
        declared_bodies = {c['name'] for _s, c in declared.cases() if 'lua' not in c}
    except Exception:                             # noqa: BLE001 -- check_playtest_matrix reports it
        declared_bodies = set()

    for name in sorted(m.scenarios):
        try:
            if m.resolve(name).kind != 'verdict':
                continue
        except mx.ManifestError:
            continue
        # A verdict scenario the harness no longer defines would otherwise drop out of this
        # gate in silence -- renamed in Lua, still listed in the manifest, and never checked
        # again. check_playtest_matrix reports the pairing separately; this refuses to pretend
        # it reviewed something it could not find.
        # A chapter case's `lua:` may bind a generic probe (#531): review what actually runs.
        entry = m.resolve(name).entry
        if entry not in funcs:
            # A chapter-declared case has no function here on purpose (#314). It cannot hold
            # a raw press() at all: cases.lua drives the game only through the `api` table,
            # and every input primitive on it is a guarded one. That is asserted directly
            # below rather than assumed -- see check_declared_cases, which checks cases.lua
            # AND the api adapter in harness.lua that it drives the game through.
            if name in declared_bodies:
                continue
            fail.append('verdict scenario %s has no function in harness.lua, so the '
                        'blind-press gate cannot review it (#238)' % name)
            continue
        for reached in sorted(mx.reaches(entry, funcs)):
            if reached in BLIND_PRESS_ALLOWED:
                continue
            count = len(re.findall(r'\bpress\(', funcs[reached][0]))
            if count:
                where = reached if reached == name else '%s (via %s)' % (reached, name)
                fail.append(
                    'verdict scenario %s drives the UI with %d raw press() call(s) in %s -- '
                    'use guardedInput/selectSemantic, or classify the state it needs (#238)'
                    % (name, count, where))


# Each site step's tile must be one its chapter declares: `visit` stands ON a village, `talk`
# stands on a rescue hull's door and Talks the hull (ch06's boarding pass).
SITE_STEPS = {'visit': 'village', 'talk': 'rescue-boat door'}


def _declared_case_violations(cases, sites, harness_src):
    """Pure half of the two declared-case guards (unit-tested in test_check_declared.py).

    `sites` is {chapter short id: {step verb: [declared [x, y] tiles]}}."""
    problems = []
    for short, case in cases:
        for i, entry in enumerate(case.get('when') or ()):
            if not isinstance(entry, dict) or len(entry) != 1:
                problems.append('%s case %s: step %d is not a single-key mapping'
                                % (short, case['name'], i))
                continue
            key, arg = list(entry.items())[0]
            if key not in SITE_STEPS:
                continue
            if not isinstance(arg, dict):
                problems.append('%s case %s: `%s` takes a mapping with x and y, got %r'
                                % (short, case['name'], key, arg))
                continue
            tile = [arg.get('x'), arg.get('y')]
            if tile not in sites.get(short, {}).get(key, []):
                problems.append(
                    '%s case %s steps `%s` at (%s,%s), which %s declares no %s at -- the '
                    'chapter YAML owns that map data, and a case coordinate that drifts '
                    'from it asserts against a tile the chapter does not have'
                    % (short, case['name'], key, tile[0], tile[1], short, SITE_STEPS[key]))
        for i, entry in enumerate(case.get('then') or ()):
            if not isinstance(entry, dict) or len(entry) != 1:
                problems.append(
                    '%s case %s: assertion %d is not a single-key mapping (`- spoke: true`, '
                    'not `- spoke`)' % (short, case['name'], i))
    # cases.lua reaches the game ONLY through the api table it is handed, so it cannot hold
    # a raw press(). Asserting it rather than trusting it: this is the file every future
    # declared case runs through, so one blind press here would un-guard all of them at once
    # (decisions.md -> "A verdict scenario may not drive the UI with a raw press()").
    for label, src in sorted(harness_src.items()):
        if re.search(r'\bpress\(', src):
            problems.append(
                '%s drives the UI with a raw press() -- every declared case reaches the game '
                'through it, so one blind press here un-guards ALL of them at once rather '
                'than one (decisions.md -> a verdict scenario may not drive the UI with a '
                'raw press())' % label)
    return problems


def _declared_api_adapter(harness):
    """The `api` table harness.lua hands to cases.lua.

    It is declared INSIDE the runner coroutine so it costs no top-level local slot, which
    also means no function owns it: `harness_functions` leaves the runner to shared text,
    which check_verdict_scenarios_are_guarded never reads. So it is carved out by name here
    and checked directly; otherwise the one piece of code every declared case drives the
    game through is the one piece nothing reviews.
    """
    start = harness.find('local function runDeclaredCase')
    if start < 0:
        return None
    end = harness.find('log("scenario: "', start)
    return harness[start:end if end > start else len(harness)]


def check_declared_cases(fail):
    """Chapter-declared playtest cases describe the chapter they live in (#314).

    Two things nothing else can catch. A `visit` or `talk` step carries a tile, and the chapter
    YAML already declares its villages and hull doors with their tiles -- so a coordinate typo
    produces a case
    that runs, walks a unit to empty ground, and FAILs blaming the chapter. And cases.lua is
    the one body every declared case shares, so a raw press() in it would defeat the
    blind-press contract for every case at once rather than for one.
    """
    sys.path.insert(0, os.path.join(REPO, 'tools', 'playtest'))
    try:
        import declared
        import matrix as mx
        cases = declared.cases()
    except Exception as exc:                      # noqa: BLE001 -- report, don't crash the lint
        fail.append('chapter-declared playtest cases do not load (%s)' % exc)
        return
    sites = {}
    for rel, d in _chapters():
        short = str(d.get('id', '')).split('-')[0]
        sites[short] = {
            'visit': [list(v['tile']) for v in (d.get('villages') or []) if v.get('tile')],
            'talk': [list(b['door']) for b in (d.get('rescue_boats') or []) if b.get('door')]}
    with open(os.path.join(REPO, 'tools/playtest/cases.lua'), encoding='utf-8') as fh:
        sources = {'tools/playtest/cases.lua': fh.read()}
    adapter = _declared_api_adapter(mx.harness_source())
    if adapter is None:
        fail.append('harness.lua no longer defines runDeclaredCase, so the api table every '
                    'declared case drives the game through cannot be reviewed')
    else:
        sources["harness.lua's declared-case api adapter"] = adapter
    fail.extend(_declared_case_violations(cases, sites, sources))


# GBA address space. 0x04-0x07 are ARCHITECTURAL (MMIO, palette, VRAM, OAM) -- fixed by the
# hardware, so a literal there is a constant, not a symbol. 0x02/0x03 (EWRAM/IWRAM) and
# 0x08/0x09 (ROM) are where OUR symbols live, and those move on every engine change.
# The leading zero is OPTIONAL: 0x8091AEC is the usual GBA shorthand, and it is literally the
# form the decomp's own symbol names encode (sub_8091AEC). Requiring `0x0` would miss exactly
# the spelling the next stale literal is most likely to be written in.
_DRIFTING_ADDR = re.compile(r'0x0?[2389][0-9A-Fa-f]{6}\b')


def check_no_hardcoded_symbol_addresses(fail):
    """The playtest Lua may not hard-code a ROM/EWRAM address. gen_symbols.py exists for
    exactly this -- "BSS/EWRAM addresses shift when engine code changes, so the Lua harness
    must never hard-code them" -- and one literal that slipped through proved the point: the
    base-tiles grid was pinned at 0x085AF5DC, the engine grew, and that address came to hold
    0x000004AB. ch03door and ch03chest then failed on their PRECONDITION, before driving a
    single input, and read for months like broken doors and chests. Nothing was wrong with
    the tile-change wiring (#238).

    A wrong address is the worst failure shape available here: it does not crash, it reads
    plausible garbage, and it indicts the feature instead of the harness.

    symbols.lua and procscr.lua are GENERATED (they are nothing but addresses) and test_* files
    use fake ones as fixtures, so all three are exempt -- the same carve-outs the other scans
    use."""
    for path in sorted(glob.glob(os.path.join(REPO, 'tools/playtest/*.lua'))):
        name = os.path.basename(path)
        if name.startswith('test_') or name in ('symbols.lua', 'procscr.lua'):
            continue
        with open(path, encoding='utf-8') as fh:
            for n, line in enumerate(fh, 1):
                if line.strip().startswith('--'):
                    continue
                for hit in _DRIFTING_ADDR.findall(line):
                    fail.append('%s:%d hard-codes the ROM/EWRAM address %s -- read it from '
                                'SYM (add it to gen_symbols.py WANTED); those addresses move '
                                'on every engine change (#238)'
                                % (os.path.relpath(path, REPO), n, hit))


def check_tool_refs_exist(fail):
    """A doc or code comment naming tools/<x>.py|rb, or a docs/<x>.md path, must
    point at a file that exists -- dangling pointers are the cheapest-to-catch form
    of comment rot (2026-07-02 comment-drift ADR)."""
    # (?<![\w/]) keeps "texttools/x.py" or "fireemblem8u/tools/..." from reading as
    # our tools/; a missing-but-gitignored target is a declared build artifact
    # (e.g. playtest/symbols.lua), not a dangling pointer.
    tool_pat = re.compile(r'(?<![\w/])tools/([\w./-]*[\w-]\.(?:py|rb|lua|sh))')
    doc_pat = re.compile(r'(?<![\w/])docs/([\w./-]*[\w-]\.md)')

    def _gitignored(rel):
        return subprocess.run(['git', 'check-ignore', '-q', rel], cwd=REPO).returncode == 0

    for d in _docs() + _handwritten_sources():
        text = _read_text(d)
        rel = os.path.relpath(d, REPO)
        for prefix, pat in (('tools', tool_pat), ('docs', doc_pat)):
            for m in pat.findall(text):
                target = '%s/%s' % (prefix, m)
                if not os.path.isfile(os.path.join(REPO, target)) and not _gitignored(target):
                    fail.append('%s references %s which does not exist' % (rel, target))


def _tileset_default_readers():
    """Our own tools -- the files that could re-declare what a keyless sidecar means."""
    out = []
    for g in ('tools/*.py', 'tools/inject/*.py', 'tools/playtest/*.py'):
        out += glob.glob(os.path.join(REPO, g))
    home = os.path.join(REPO, 'tools', 'map_tileset_tool.py')
    return [p for p in sorted(out)
            if os.path.isfile(p) and p != home
            and not os.path.basename(p).startswith('test_')]


def check_one_tileset_default(fail):
    """A sidecar that names no tileset means `snowy-bern`, and ONE module may say so (#377).

    `map_tileset_tool.DEFAULT_TILESET` is the home: it owns tilesets, it imports nothing but
    stdlib, and every reader can therefore reach it -- including `map_donor`, which commits to
    "stdlib + our own map_tileset_tool only" and reads `CHNN_LAYOUT` out of build_campaign's
    SOURCE with a regex rather than importing it.

    The copies were not harmless. `map_donor` is the READ side: its keyless resolution decides
    which tileset a map is scored against, which decides IMPASSABLE, which decides the donor it
    REPORTS -- the number an ADR quotes. `import_map_layout` is the WRITE side, so a divergence
    there is baked into the sidecar rather than merely misread.

    Matched by AST, not by line. A line scan misses a `get(` whose default wrapped onto the
    next line, and -- worse -- FIRES ON PROSE: the home module's own comment explains this rule
    in exactly the words it would flag, and a guard that rejects its own warning is worse than
    none. It also keys on the DEFAULT VALUE rather than the key name, because the same literal
    was also the default of a `--tileset` CLI flag, which a `'tileset'`-keyed check cannot see.
    """
    import map_tileset_tool
    default = map_tileset_tool.DEFAULT_TILESET
    for path in _tileset_default_readers():
        with open(path, encoding='utf-8') as fh:
            text = fh.read()
        if default not in text:
            continue
        try:
            tree = ast.parse(text)
        except SyntaxError:
            continue
        for node in ast.walk(tree):
            if not (isinstance(node, ast.Call)
                    and isinstance(node.func, ast.Attribute) and node.func.attr == 'get'
                    and len(node.args) == 2):
                continue
            arg = node.args[1]
            if isinstance(arg, ast.Constant) and arg.value == default:
                fail.append(
                    '%s:%d re-declares the keyless-sidecar default as %r -- read '
                    'map_tileset_tool.DEFAULT_TILESET instead, so repointing it moves every '
                    'reader together (#377)'
                    % (os.path.relpath(path, REPO), node.lineno, default))


def check_campaign_declares_no_chapter_list(fail):
    """`campaign.yaml` must not restate the chapter list; the chapter files own it.

    A chapter's number and name live in its own `chapters/ch*.yaml`,
    `tools/campaign_chapters.py` is the single reader (#312), and `docs/CHAPTERS.md` is
    generated from that. The copy that used to sit in `campaign.yaml` was hand-kept and
    unread, which is the combination that rots without symptom: by the time #30 looked, it
    omitted the prologue, declared `count: 7` for a nine-chapter campaign, and named every
    chapter from ch04 on one number too low.

    Nothing read it, so nothing broke -- it misled a reader instead, which is the whole
    cost and the whole reason this is a gate rather than a fixed typo."""
    import yaml
    for path in _campaign_yamls():
        with open(path, encoding='utf-8') as fh:
            data = yaml.safe_load(fh)
        if isinstance(data, dict) and 'chapters' in data:
            fail.append(
                '%s restates the chapter list (`chapters:`) -- that fact belongs to '
                'chapters/ch*.yaml, read through tools/campaign_chapters.py and generated '
                'into docs/CHAPTERS.md' % os.path.relpath(path, REPO))


# Lines that NAME the record rather than restate the concept. A retirement's TITLE has to
# contain the words it retired -- "We wrapped on-map talk at 29 CHARACTERS; the engine measures
# PIXELS" is the name of the very decision that killed the character wrap -- so a comment citing
# it by name is testimony, exactly as docs/decisions/ is exempt wholesale. Kept to EXACT title
# phrases: a general "mentions decisions.md" escape would let any drift hide behind a citation,
# and the registry's own notes warn twice that a guard which rejects its own warning is worse
# than none.
DEAD_CONCEPT_CITATIONS = (
    # The title fragment, WITHOUT its "We wrapped on-map" opening: a wrapped comment breaks
    # the line wherever it breaks, and three of the four live citations put the break inside
    # the title. Matching from "talk at" is still specific to this one record.
    r'talk at 29 CHARACTERS',
    # A line that restores something ADR 0367 archived names it on purpose.
    r'ADR 0367',
)


def check_no_dead_concepts(fail):
    """Retired terms/mechanisms must not survive in docs OR hand-written code
    comments (the 2026-07-02 incident: a superseded mechanism lived on in a
    build_campaign.py header and got copied into an ADR as fact).

    The decision record is exempt, because a decision to RETIRE something has to name the
    thing it retired -- that is the whole content of the record. The exemption used to be the
    single file `decisions.md`; since #384 the records are `docs/decisions/*.md` and the
    index is generated from them, so the exemption follows the content into the directory.
    Everything outside it is still held: the point of this gate is that a dead concept must
    not be restated anywhere it could be mistaken for current fact.

    A research TRANSCRIPT (`docs/research/transcripts/`) is exempt for the same reason: it is a
    verbatim record of what was said at the time (research 0023's panel debated the death
    prices ADR 0384 retires), so it cannot be edited when a phrase it quotes dies, and its
    record labels it as opinion, never current fact."""
    pat = re.compile('|'.join(DEAD_CONCEPTS), re.I)
    cited = re.compile('|'.join(DEAD_CONCEPT_CITATIONS), re.I)
    for d in _testimony_files():
        with open(d, encoding='utf-8') as fh:
            for i, line in enumerate(fh, 1):
                m = pat.search(line)
                if m and not cited.search(line):
                    fail.append('dead concept %r in %s:%d'
                                % (m.group(0), os.path.relpath(d, REPO), i))


# What the prose gates read: every doc and hand-written source, less the RECORD (the ADRs and
# their index, the research transcripts), which has to name what it retired or quote what was
# said. `generated` dirs are exempt too for a gate whose sources are scanned instead.
TESTIMONY_EXEMPT = (('docs', 'decisions'), ('docs', 'research', 'transcripts'))


def _testimony_files(extra_exempt=()):
    exempt_dirs = tuple(os.path.join(REPO, *parts) + os.sep
                        for parts in TESTIMONY_EXEMPT + tuple(extra_exempt))
    return [d for d in _docs() + _handwritten_sources()
            if os.path.basename(d) != 'decisions.md' and not d.startswith(exempt_dirs)]


# "ours" is the code's id for the rom hack (`game = 'ours'`); in prose it read as a riddle beside
# "vanilla" (Nicolas, 2026-10-29), so prose names the game Manchego Stars (#588). The word is
# held, not the meaning: a plain possessive is rephrased too, because no pattern can tell
# "one of ours" (the player's) from "ours" (the game), and both read the same to a stranger.
# Not part of a longer name: `ours_only`, `ours-ch03`, 'ours', ours.c, a path's `sim/ours/`.
# The `/` exclusion also passes prose like "the ours/vanilla split"; none is written, and a path
# segment cannot be told from it by pattern.
OURS = re.compile(r"(?<![\w'`\-/])ours(?![\w'`\-/]|\.\w)", re.I)
# A quoted span is not the author's prose: a code id in backticks, or a line of dialogue or the
# book in double quotes ("She said the fishermen were ours to take.").
QUOTED_SPAN = re.compile('`[^`\n]*`|"[^"\n]*"|\u201c[^\u201d\n]*\u201d'
                         # a format key (`%(ours)d`, `{ours}`) is a code id too
                         r'|%\(\w+\)|\{\w+\}')
# A usage line (`python3 tools/playtest/campaign_env.py ours ...`) is a command, not prose.
COMMAND_LINE = re.compile(r'^\s*(?:\$ )?(?:python3|make)\s')
# A Python string that is an identifier, not a sentence: 'ours', 'ours-ch03', a path.
ID_LITERAL = re.compile(r'^[\w\-./:@+]*$')
# The YAML keys whose value is GAME text -- dialogue, quotes, help and visit lines, a FE8 line
# quoted as vanilla shipped it: written in the story's voice, where "ours" is a word, never a
# name for the rom hack. Their comments are still prose.
GAME_TEXT_KEYS = ('script', 'death_quote', 'defeat_quote', 'taunt', 'help_text', 'visit_text',
                  'vanilla_text')
# `title` and `text` are game text in a CHAPTER (its name, a scene's boxes); campaign.yaml's
# `gameplay:` entries use the same keys for wiki prose about how the game differs.
CHAPTER_TEXT_KEYS = GAME_TEXT_KEYS + ('title', 'text')


def _game_text_key(keys):
    return re.compile(r'^(\s*(?:- )?)(?:%s):(.*)$' % '|'.join(keys))
# A YAML `key: "value"` line: the quotes delimit the author's own value, not a quotation.
YAML_QUOTED_VALUE = re.compile(r'^(\s*(?:- )?[\w-]+:\s*)"(.*)"(\s*(?:#.*)?)$')
# A YAML `game:` value is the game id itself (`game: ours,` in a flow map): data.
YAML_ID_VALUE = re.compile(r'(\bgame:\s*)ours\b')


def _names_ours(line):
    """Does this line of prose name the game "ours"? The one predicate the gate and its tests
    share."""
    return not COMMAND_LINE.match(line) and bool(OURS.search(QUOTED_SPAN.sub('', line)))


def _comment_part(line, marks):
    """The text from the first comment mark that is not inside a quoted string, else ''."""
    quote = None
    i = 0
    while i < len(line):
        c = line[i]
        if quote:
            if c == '\\':
                i += 2
                continue
            if c == quote:
                quote = None
        elif c in '"\'':
            quote = c
        elif any(line.startswith(m, i) for m in marks):
            return line[i:]
        i += 1
    return ''


def _python_prose(text):
    """(line, text) for every comment and every non-identifier string (docstrings, messages).

    Python 3.12 splits an f-string into FSTRING_START/MIDDLE/END tokens (CI runs 3.12); its
    MIDDLE parts are the literal text, read like any string's body."""
    import io
    import tokenize
    fstring_middle = getattr(tokenize, 'FSTRING_MIDDLE', None)
    try:
        for tok in tokenize.generate_tokens(io.StringIO(text).readline):
            if tok.type == tokenize.COMMENT:
                yield tok.start[0], tok.string
                continue
            if tok.type == tokenize.STRING:
                # Its delimiters off, so QUOTED_SPAN cannot read the string itself as a quote.
                lit = tok.string.lstrip('rbfuRBFU')
                fence = 3 if lit[:3] in ('"' * 3, "'" * 3) else 1
                body = lit[fence:-fence]
            elif tok.type == fstring_middle:
                body = tok.string
            else:
                continue
            if not ID_LITERAL.match(body):
                for k, line in enumerate(body.split('\n')):
                    yield tok.start[0] + k, line
    except (tokenize.TokenError, IndentationError, SyntaxError):
        return   # check_python_compiles owns a file that does not parse


def _yaml_prose(lines, keys=GAME_TEXT_KEYS):
    """Every line but GAME text (`keys`: a value on the key's line, and every line nested
    under the key), whose comments are still prose. A double-quoted value is the author's
    own, so its quotes come off."""
    game_text_key = _game_text_key(keys)
    game = None
    for i, line in enumerate(lines, 1):
        indent = len(line) - len(line.lstrip())
        if game is not None and line.strip() and indent <= game:
            game = None
        if game is not None:
            yield i, _comment_part(line, ('#',))
            continue
        m = game_text_key.match(line)
        if m:
            # The KEY's column, past a list item's `- `: a sibling key of the same item
            # (`  - script:` then `    why:`) ends the block.
            game = len(m.group(1))
            yield i, _comment_part(m.group(2), ('#',))
            continue
        q = YAML_QUOTED_VALUE.match(line)
        yield i, YAML_ID_VALUE.sub(r'\1', (q.group(1) + q.group(2) + q.group(3)) if q else line)


def _c_prose(lines):
    """The comments of C source: `//` to the line's end, and `/* ... */` across lines."""
    block = False
    for i, line in enumerate(lines, 1):
        out = []
        rest = line
        while rest:
            if block:
                end = rest.find('*/')
                out.append(rest if end < 0 else rest[:end])
                if end < 0:
                    break
                block, rest = False, rest[end + 2:]
                continue
            tail = _comment_part(rest, ('/*', '//'))
            if not tail:
                break
            if tail.startswith('//'):
                out.append(tail)
                break
            block, rest = True, tail[2:]
        yield i, ' '.join(out)


def _patch_prose(lines):
    """An engine patch: its message (everything before the first `diff --git`) whole, then
    the C comments of the lines it adds or keeps (a removed `-` line is the old code)."""
    hunk = None
    for i, line in enumerate(lines, 1):
        if hunk is None and not line.startswith('diff --git'):
            yield i, line
        elif line.startswith(('@@', 'diff --git')):
            # A hunk is read on its own: comment state never carries across a gap.
            for item in _patch_hunk_prose(hunk or []):
                yield item
            hunk = []
        elif line[:1] in ('+', ' ') and not line.startswith('+++'):
            hunk.append((i, line[1:]))
    for item in _patch_hunk_prose(hunk or []):
        yield item


def _patch_hunk_prose(hunk):
    """One hunk's C comments; a hunk that opens inside a block comment (a ` * ...` line
    first) is read as one."""
    if not hunk:
        return
    texts = [t for _, t in hunk]
    if texts[0].lstrip().startswith('*') and not texts[0].lstrip().startswith('*/'):
        texts[0] = '/*' + texts[0]
    for k, text in _c_prose(texts):
        yield hunk[k - 1][0], text


def _prose_lines(path, text):
    """(line number, prose) for the author's own words in one file: a doc whole, a YAML file
    but its game text, a source file's comments (and, for Python, its non-identifier
    strings)."""
    ext = os.path.splitext(path)[1]
    if ext == '.py':
        return _python_prose(text)
    lines = text.split('\n')
    if ext == '.md':
        return enumerate(lines, 1)
    if ext == '.yaml':
        chapter = os.sep + 'chapters' + os.sep in path
        return _yaml_prose(lines, CHAPTER_TEXT_KEYS if chapter else GAME_TEXT_KEYS)
    if ext in ('.c', '.h'):
        return _c_prose(lines)
    if ext == '.patch':
        return _patch_prose(lines)
    marks = ('--',) if ext == '.lua' else ('#',)
    return ((i, _comment_part(line, marks)) for i, line in enumerate(lines, 1))


# The gate's own tests and canaries plant "ours" on purpose; every other test's comments and
# docstrings are prose like any source's.
PROSE_GATE_FIXTURES = ('test_check_comment_drift.py', 'test_check_canaries.py')


def _prose_test_files():
    """The `test_*` files `_handwritten_sources` leaves out (they quote dead concepts as
    fixtures), less this gate's own fixtures."""
    out = []
    for g in CODE_GLOBS:
        out += glob.glob(os.path.join(REPO, g), recursive=True)
    return sorted(p for p in out if os.path.isfile(p)
                  and os.path.basename(p).startswith('test_')
                  and os.path.basename(p) not in PROSE_GATE_FIXTURES)


def check_prose_names_manchego_stars(fail):
    """Prose names the rom hack Manchego Stars, never "ours" (#588).

    `ours` stays the code's game id: a quoted id (`ours`, 'ours') and a variable are code, not
    prose. The scene book (docs/scenes/) is exempt as GENERATED from the chapter YAML's
    dialogue, which this gate already skips at its source."""
    for d in _testimony_files(extra_exempt=(('docs', 'scenes'),)) + _prose_test_files():
        with open(d, encoding='utf-8') as fh:
            text = fh.read()
        for i, line in _prose_lines(d, text):
            if _names_ours(line):
                fail.append('%s:%d names the game "ours" in prose -- say Manchego Stars (vs '
                            'vanilla), or rephrase a possessive; quote a code id in backticks'
                            % (os.path.relpath(d, REPO), i))


def check_generated_indexes_fresh(fail):
    """docs/CHAPTERS.md, docs/CLASSES.md and docs/decisions.md are GENERATED; a hand edit or
    a source change without a regen is silent drift. Regenerate in memory and diff against
    the committed file.

    decisions.md joined this list on #384, when it stopped being a 728 KB document and became
    the index over docs/decisions/*.md. Editing the index by hand now loses the edit
    on the next regen, so the gate has to say so."""
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import gen_chapter_index
    import gen_class_index
    import gen_decisions_index
    research = functools.partial(gen_decisions_index.generate, gen_decisions_index.RESEARCH)
    for gen, rel, tool in ((gen_chapter_index.generate, 'docs/CHAPTERS.md', 'gen_chapter_index'),
                           (gen_class_index.generate, 'docs/CLASSES.md', 'gen_class_index'),
                           (gen_decisions_index.generate, 'docs/decisions.md',
                            'gen_decisions_index'),
                           (research, 'docs/research.md', 'gen_decisions_index')):
        path = os.path.join(REPO, rel)
        want = gen()[0]
        have = _read_text(path) if os.path.isfile(path) else None
        if have != want:
            fail.append('%s is stale vs its sources -- regenerate: python3 tools/%s.py'
                        % (rel, tool))


# ── Engine campaign-agnosticism (the Engine/Content Boundary Rule, mechanized) ─────
# Hand-written engine code must never name a campaign character: build_campaign INJECTS
# names into the fireemblem8u working tree at build time, so the committed engine sources
# stay reusable for any campaign ("braulo" belongs in YAML, not a .c). This was a
# code-review rule (AGENTS.md Engine/Content Boundary Rule); now a gate. Scope = what WE
# author -- engine/** (the engine patch series included, #410); the submodule is vanilla +
# build-injected and never committed by us, so it's deliberately excluded. Decision:
# docs/decisions.md -> Coordination model (mechanize the name-in-C check).
ENGINE_SOURCE_GLOBS = ('engine/**/*.c', 'engine/**/*.h', 'engine/**/*.s',
                       'engine/patches/**/*.patch', 'tools/inject/decomp.py')


def _campaign_character_ids():
    """Lowercased character ids from every pcs/npcs YAML -- the campaign-specific tokens
    engine code must not hardcode. Read off the `id:` line so the lightweight checks job
    needs no YAML load."""
    ids = set()
    for sub in ('pcs', 'npcs'):
        for f in glob.glob(os.path.join(REPO, 'campaigns/**', sub, '*.yaml'), recursive=True):
            m = re.search(r'(?m)^id:\s*([A-Za-z0-9_-]+)', _read_text(f))
            if m:
                ids.add(m.group(1).lower())
    return ids


def _engine_name_hits(ids, text):
    """(token, lineno) for each campaign character id named in `text`. Word-boundaried and
    case-insensitive, so 'brie' never matches 'brief' but 'BRAULO' in a comment is caught.
    Pure (no I/O) so it's unit-tested directly."""
    if not ids:
        return []
    pat = re.compile(r'\b(' + '|'.join(re.escape(i) for i in sorted(ids)) + r')\b', re.I)
    hits = []
    for n, line in enumerate(text.splitlines(), 1):
        m = pat.search(line)
        if m:
            hits.append((m.group(1).lower(), n))
    return hits


def check_purple_bank_blankers_known(fail):
    """No vanilla screen may blank the cast map-sprite OBJ bank (0x0B) unnoticed.

    #218: our custom cast render from purple OBJ bank 0x0B. Vanilla treats that bank as
    scratch -- a screen calls ApplyUnitSpritePalettes() and then zeroes it, because nothing
    of vanilla's own renders from there. A zeroed 16-colour bank draws every index as
    colour 0, so the whole cast comes out as correctly shaped BLACK SILHOUETTES: right
    sheet, right position, no colour.

    We found two such screens by hand (Pick Units, then the Character list) and only found
    the second because the first was reported as a bug -- they are spelled differently
    (`PAL_OBJ(0x0B)` vs the raw `gPaletteBuffer + 0x1B0`, which is 0x100 + 0x0B*0x10). This
    check closes that: every literal reference to bank 0x0B in a palette fill anywhere in
    the decomp must be a site inject.map_sprites.PURPLE_BANK_BLANKERS already patches out. A
    third screen -- new, or arriving with a decomp bump -- fails here instead of silently
    blackening a roster.
    """
    src_dir = os.path.join(REPO, 'fireemblem8u', 'src')
    if not os.path.isdir(src_dir):
        print('check_purple_bank_blankers_known: skipping (fireemblem8u submodule not '
              'checked out)')
        return
    bc = _injector().injector_source()
    # Which decomp files PURPLE_BANK_BLANKERS covers. Its entries are (PATH_CONST, orig,
    # hooked), so read the constant names out of the tuple rather than importing
    # build_campaign (which would pull in Pillow/yaml for a lint).
    block = bc[bc.index('PURPLE_BANK_BLANKERS = ('):]
    block = block[:block.index('\n)')]
    known = {name.lower() for name in re.findall(r'^\s*\((\w+)_C,', block, re.M)}

    # MUST read HEAD, not the working tree: the build patches these very fills out, so a
    # post-build tree shows nothing and the check would pass vacuously. (Same doctrine as
    # vanilla_decomp_text -- our decomp edits are build artifacts.)
    import subprocess
    env = {k: v for k, v in os.environ.items()
           if not k.startswith('GIT_')}
    # bank 0x0B, both spellings: PAL_OBJ(0x0B|0xB|11) and the raw gPaletteBuffer offset
    # (0x1B0 == 0x100 + 0x0B*0x10).
    pattern = (r'CpuFastFill\( *0, *(PAL_OBJ\( *(0x0?[Bb]|11) *\)'
               r'|gPaletteBuffer \+ 0x1B0)')
    r = subprocess.run(['git', '-C', os.path.join(REPO, 'fireemblem8u'), 'grep', '-nE',
                        pattern, 'HEAD', '--', 'src'],
                       capture_output=True, text=True, env=env)
    if r.returncode not in (0, 1):                   # 1 == no matches, which is fine
        fail.append('check_purple_bank_blankers_known: git grep failed: %s'
                    % (r.stderr or '').strip())
        return
    for line in r.stdout.splitlines():
        m = re.match(r'HEAD:src/(\w+)\.c:', line)
        if not m:
            continue
        if m.group(1).lower() not in known:
            fail.append(
                'src/%s.c blanks the cast map-sprite OBJ bank 0x0B but is not in '
                'inject.map_sprites.PURPLE_BANK_BLANKERS -- the cast would render as black '
                'silhouettes on that screen (#218). Add it there, do not silence this.'
                % m.group(1))


def check_engine_campaign_agnostic(fail):
    ids = _campaign_character_ids()
    if not ids:
        return
    for g in ENGINE_SOURCE_GLOBS:
        for path in glob.glob(os.path.join(REPO, g), recursive=True):
            rel = os.path.relpath(path, REPO)
            for tok, n in _engine_name_hits(ids, _read_text(path)):
                fail.append('engine: %s:%d names campaign character %r -- engine code must be '
                            'campaign-agnostic; inject it from YAML (AGENTS.md Engine/Content '
                            'Boundary Rule)' % (rel, n, tok))


# ── Save-layout stability (so testers can carry their .sav across builds) ──────────
# A battery .sav is accepted on a new build iff its validity magics + checksum still
# match (bmsave-lib.c ReadGlobalSaveInfo, the magic16/magic32/checksum condition; the
# per-block form is ReadSaveBlockInfo). Those magics are constant, so a
# rebuild alone never invalidates a save -- the ONLY thing that can is the save-block
# LAYOUT shifting, which moves the old bytes to wrong offsets and fails the checksum.
# struct GameSaveBlock's size is driven by two array dims; pin them (and the magics) so
# the day a submodule bump grows the roster/chapter arrays, CI goes red and that drop
# (and only that drop) needs the #59 starter-save fallback. Decision: docs/decisions.md
# -> Playtest distribution: carry-forward saves. Source-only grep (no compile), so it
# self-skips with the rest when the submodule is absent.
PINNED_SAVE_LAYOUT = {
    'BWL_ARRAY_NUM': 0x46,   # roster size  -> sizeof(GameSaveBlock.pidStats)
    'WIN_ARRAY_NUM': 0x30,   # chapter count -> sizeof(GameSaveBlock.chapterStats)
    'SAVEMAGIC16': 0x200A,   # save-block validity magic (constant)
    'SAVEMAGIC32': 0x40624,  # save-block validity magic (constant)
}


def _parse_save_layout_constants(text):
    """Pull the pinned save-layout constants out of decomp header text. Handles both the
    `#define BWL_ARRAY_NUM 0x46` form and the `SAVEMAGIC16 = 0x200A,` enum form. The word
    boundary keeps SAVEMAGIC32 from capturing SAVEMAGIC32_ARENA. Missing names are omitted."""
    out = {}
    for name in PINNED_SAVE_LAYOUT:
        m = re.search(r'\b' + re.escape(name) + r'\b\s*=?\s*(0x[0-9A-Fa-f]+|\d+)', text)
        if m:
            out[name] = int(m.group(1), 0)
    return out


def _save_layout_drift(found):
    """Drift messages comparing parsed constants `found` against PINNED_SAVE_LAYOUT."""
    msgs = []
    for name, want in PINNED_SAVE_LAYOUT.items():
        if name not in found:
            msgs.append('save-layout constant %s not found in the decomp -- header '
                        'restructured; testers\' saves may break (see #59)' % name)
        elif found[name] != want:
            msgs.append('save-layout constant %s changed (%#x -> %#x): struct GameSaveBlock '
                        'shifts, so old battery saves fail the checksum and auto-wipe. Ship a '
                        'per-release starter save for this drop (#59 fallback) and re-pin here.'
                        % (name, want, found[name]))
    return msgs


def check_save_layout_stable(fail):
    """Guard that a tester's battery .sav still loads on a new build (#59 carry-forward)."""
    header = os.path.join(REPO, 'fireemblem8u', 'include', 'bmsave.h')
    if not os.path.isfile(header):
        print('check_save_layout_stable: skipping (fireemblem8u submodule not checked out)')
        return
    found = _parse_save_layout_constants(_read_text(header))
    fail.extend(_save_layout_drift(found))


# ── Desk map (advisory since feature-flow) ────────────────────────────────────────
# Which "desk" historically owns which file. Since 2026-06-24 this is an ADVISORY signal
# (check_lane_ownership notes a cross-desk change), NOT a gate -- the hard invariant is
# check_engine_campaign_agnostic. Anything not listed is shared (tools/inject/**, docs/**,
# HANDOFF.md, CLAUDE.md, Makefile, ...). Decision: docs/decisions.md -> Coordination model (#66).
PIPELINE_EXCLUSIVE_FILES = {
    'tools/difficulty.py', 'tools/fe_combat.py', 'tools/check.py', 'tools/build.sh',
    'tools/worktree-setup.sh', 'tools/test_difficulty.py', 'tools/test_fe_combat.py',
    'tools/test_check_lanes.py', 'tools/test_check_save_layout.py',
    'tools/make_bps.py', 'tools/test_make_bps.py', 'tools/test_llm_player.py',
}
PIPELINE_EXCLUSIVE_DIRS = ('tools/playtest/', 'tools/hooks/', '.github/workflows/')
# build_campaign.py's passes moved to tools/inject/ in #389 and stayed content; the older
# inject modules beside them (decomp, hosts, ...) are shared, as they were.
CONTENT_EXCLUSIVE_FILES = {
    'tools/build_campaign.py', 'tools/portrait_tool.py', 'tools/map_sprite_tool.py',
    'tools/ref_to_bust.py', 'tools/inject/arena.py', 'tools/inject/asset_table.py',
    'tools/inject/backgrounds.py', 'tools/inject/battle_anims.py', 'tools/inject/boot.py',
    'tools/inject/cast.py', 'tools/inject/chapter_ids.py', 'tools/inject/chapter_settings.py',
    'tools/inject/chapters/ch01.py', 'tools/inject/chapters/ch02.py',
    'tools/inject/chapters/ch03.py', 'tools/inject/chapters/ch04.py',
    'tools/inject/chapters/ch05.py', 'tools/inject/chapters/ch06.py',
    'tools/inject/chapters/prologue.py', 'tools/inject/crit_flourish.py',
    'tools/inject/death_quotes.py', 'tools/inject/hosting.py', 'tools/inject/item_icons.py',
    'tools/inject/map_sprites.py', 'tools/inject/maps.py', 'tools/inject/messages.py',
    'tools/inject/montage.py', 'tools/inject/names.py', 'tools/inject/platforms.py',
    'tools/inject/portraits.py', 'tools/inject/raw_pids.py', 'tools/inject/recruit.py',
    'tools/inject/reskins.py', 'tools/inject/scene_actors.py', 'tools/inject/scenes.py',
    'tools/inject/sms.py', 'tools/inject/stats.py', 'tools/inject/terrain.py',
    'tools/inject/test_chapter.py', 'tools/inject/text.py', 'tools/inject/title.py',
    'tools/inject/traps.py', 'tools/inject/units.py', 'tools/inject/villages.py',
    'tools/inject/warm.py', 'tools/test_inject_arena.py', 'tools/test_inject_asset_table.py',
    'tools/test_inject_battle_anims.py', 'tools/test_inject_cast.py', 'tools/test_inject_ch01.py',
    'tools/test_inject_ch03.py', 'tools/test_inject_ch04.py', 'tools/test_inject_ch05.py',
    'tools/test_inject_ch06.py', 'tools/test_inject_chapter_settings.py',
    'tools/test_inject_decomp.py', 'tools/test_inject_hosting.py', 'tools/test_inject_hosts.py',
    'tools/test_inject_item_icons.py', 'tools/test_inject_map_sprites.py',
    'tools/test_inject_messages.py', 'tools/test_inject_platforms.py',
    'tools/test_inject_prologue.py', 'tools/test_inject_raw_pids.py',
    'tools/test_inject_recruit.py', 'tools/test_inject_reskins.py', 'tools/test_inject_scenes.py',
    'tools/test_inject_sms.py', 'tools/test_inject_stats.py', 'tools/test_inject_text.py',
    'tools/test_inject_traps.py', 'tools/test_inject_units.py', 'tools/test_inject_villages.py',
    'tools/test_inject_warm.py',
}
CONTENT_EXCLUSIVE_DIRS = ('campaigns/',)


def _file_lane(path):
    """The lane that exclusively owns `path` ('pipeline'|'content'), or None if shared."""
    path = path.replace(os.sep, '/')
    if path in PIPELINE_EXCLUSIVE_FILES or path.startswith(PIPELINE_EXCLUSIVE_DIRS):
        return 'pipeline'
    if path in CONTENT_EXCLUSIVE_FILES or path.startswith(CONTENT_EXCLUSIVE_DIRS):
        return 'content'
    return None


def _lane_violations(lane, changed_files):
    """(path, owner) for each changed file the current `lane` may NOT edit. Enforced only when
    you are IN a lane -- i.e. a worktree on an inst/<track> branch, which is where two instances
    run concurrently and could collide. The primary checkout has no lane: it's the unrestricted
    integration/solo tree (only ever one of you there), so nothing is a violation. Shared files
    never violate from either lane."""
    if lane is None:
        return []
    out = []
    for path in changed_files:
        owner = _file_lane(path)
        if owner is not None and owner != lane:
            out.append((path, owner))
    return out


def _git(args):
    """Run git against REPO. `cwd=` alone is NOT enough: git exports GIT_DIR /
    GIT_INDEX_FILE / GIT_WORK_TREE while a hook runs, and those OVERRIDE cwd -- so under
    pre-commit this inspected whatever repo invoked the hook rather than REPO. Harmless
    while they are the same repo, but it made the guard untestable (a fixture repo was
    silently ignored in favour of the real one) and it is the documented footgun in
    docs/decisions.md "Operational Gotchas". Target REPO with -C and a stripped env."""
    import subprocess
    try:
        env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        r = subprocess.run(['git', '-C', REPO] + args, capture_output=True, text=True,
                           env=env)
        return r.stdout.strip()
    except Exception:
        return ''


# ── HANDOFF may only be authored on main (2026-07-30) ──────────────────────────
# HANDOFF.md describes GLOBAL live state, but it is a tracked repo-root file, so every
# branch and worktree gets a private copy that stops describing the project and starts
# describing "the project as this branch last saw it". Merge the branch and its stale copy
# overwrites main's. That is not hypothetical: the ch05 merge (2026-07-30) put ch04 back to
# a "WIP checkpoint" four committed stages out of date, and the only reason it surfaced was
# that `git pull` refused to clobber an unrelated local edit.
#
# It had already been caught once, on 2026-07-21, and the mitigation was a HANDOFF note
# saying "keep the copies in sync". Nine days later it failed. Remembering is not a control,
# so this is the control: a branch may not INVENT its own HANDOFF.
#
# Two states pass, and the second is what makes the rule livable:
#   * UNTOUCHED  -- the branch never edited HANDOFF (git's 3-way merge then keeps main's
#     version, so main advancing while the branch is open is harmless and must not fail);
#   * SYNCED     -- the branch's copy is byte-identical to main's tip. Tolerated, never
#     advised: a copy made on the branch drifts again with main's next refresh (ADR 0390).
# Anything else is a branch carrying live state it does not own, and the guard's message
# names the fix for how it got there (ADR 0390): unstage a staged edit; merge main's own
# unpushed commits once they are pushed; restore the branch's starting copy over its own.

HANDOFF_FILE = 'HANDOFF.md'


def _handoff_branch_state():
    """('ok', '') | ('diverged', detail) | ('unknown', reason) for HANDOFF.md on this branch.

    'unknown' (shallow clone, detached HEAD, no origin/main) never fails the build -- a guard
    that cannot see the base must not invent a violation."""
    branch = os.environ.get('GITHUB_HEAD_REF', '') or _git(['rev-parse', '--abbrev-ref', 'HEAD'])
    if branch in ('main', 'master', 'HEAD', ''):
        return 'ok', ''
    base_ref = os.environ.get('GITHUB_BASE_REF', '') or 'main'
    main_ref = next((r for r in ('origin/' + base_ref, base_ref)
                     if _git(['rev-parse', '--verify', '--quiet', r])), '')
    if not main_ref:
        return 'unknown', 'no %s ref in this clone' % base_ref
    base = _git(['merge-base', 'HEAD', main_ref])
    if not base:
        return 'unknown', 'no merge-base with %s (shallow clone?)' % main_ref
    staged = [l for l in _git(['diff', '--cached', '--name-only']).splitlines() if l.strip()]
    edited = (HANDOFF_FILE in staged
              or HANDOFF_FILE in _diff_names(base))
    if not edited:
        return 'ok', ''                                  # UNTOUCHED
    # The INDEX, not HEAD: the commit that undoes a drift (a merge of main, or the branch's
    # starting copy restored) is checked here before it exists.
    if not _git(['diff', '--cached', '--name-only', main_ref, '--', HANDOFF_FILE]):
        return 'ok', ''                                  # SYNCED to main's tip
    if HANDOFF_FILE in staged:
        return 'diverged', ('staged for commit on `%s`. Fix: `git restore --staged --worktree '
                            '%s` drops the edit' % (branch, HANDOFF_FILE))
    # Branch commits that touch HANDOFF and are not on the local main: none means they are
    # main's own commits, not yet pushed, that the branch was cut on top of
    mains = (main_ref != base_ref and bool(_git(['rev-parse', '--verify', '--quiet', base_ref]))
             and not _git(['log', '--format=%H', '%s..HEAD' % base_ref, '--', HANDOFF_FILE]))
    if mains:
        fix = ('they are %s\'s own unpushed commits: push %s, then `git merge %s` into the '
               'branch' % (base_ref, base_ref, main_ref))
    else:
        # a local main still holding unpushed HANDOFF commits would be undone by the restore
        first = ''
        if (main_ref != base_ref and _git(['rev-parse', '--verify', '--quiet', base_ref])
                and _git(['log', '--format=%H', '%s..%s' % (main_ref, base_ref), '--',
                          HANDOFF_FILE])):
            first = 'push %s and `git merge %s` first; then ' % (base_ref, main_ref)
        fix = ('the branch wrote it: %srestore the copy it started from and commit it '
               '(`git checkout $(git merge-base %s HEAD) -- %s`), so its net change is zero'
               % (first, main_ref, HANDOFF_FILE))
    return 'diverged', ('committed on `%s` and it differs from %s. Fix: %s'
                        % (branch, main_ref, fix))


def check_every_test_actually_runs(fail):
    """No TestCase may be defined AFTER its file's `unittest.main()`.

    `make test` -- what CI runs -- executes each test file as a SCRIPT, so `unittest.main()`
    collects only what is already defined when it is reached and then exits. A class below it
    is dead: it never runs, it never fails, and `-m unittest` still collects it, so the two
    ways of running the suite disagree in silence.

    Found 2026-08-15 in the injector's then-single test file, where the runner sat at line ~4776 of
    5723 and TWELVE classes -- 88 tests, all 26 of Ch04Stage4Scenes among them -- had never
    run under CI. They all passed once enabled, which is the point: nothing was going to tell
    us. Same family as `check_verdict_scenarios_are_guarded` -- a green suite that is not
    measuring what it claims.

    Parsed with `ast`, not regex: the first cut matched `class X(unittest.TestCase)` literally,
    which misses `class TestOutline(PosesToFeditorCase)` (a real shape in
    test_poses_to_feditor.py) and `(unittest.TestCase, SomeMixin)`; and it located the runner
    by substring, so writing `unittest.main()` in a COMMENT -- documenting this very rule --
    would have failed the build. A class counts if it defines a `test_*` method or inherits
    from anything defined in the same file, which is as much as a static read can honestly say.
    """
    for path in sorted(glob.glob(os.path.join(REPO, 'tools', 'test_*.py'))
                       + glob.glob(os.path.join(REPO, 'tools', 'playtest', 'test_*.py'))):
        src = _read_text(path)
        try:
            tree = ast.parse(src)
        except SyntaxError as exc:
            fail.append('%s does not parse: %s' % (os.path.relpath(path, REPO), exc))
            continue
        main_line = None
        for node in ast.walk(tree):
            if (isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute)
                    and node.func.attr == 'main'
                    and isinstance(node.func.value, ast.Name)
                    and node.func.value.id == 'unittest'):
                main_line = node.lineno if main_line is None else min(main_line, node.lineno)
        if main_line is None:
            continue
        local = {n.name for n in tree.body if isinstance(n, ast.ClassDef)}
        dead = []
        for node in tree.body:
            if not isinstance(node, ast.ClassDef) or node.lineno <= main_line:
                continue
            bases = {ast.unparse(b) for b in node.bases}
            looks_like_tests = (any(b.endswith('TestCase') for b in bases)
                                or bases & local
                                or any(isinstance(f, (ast.FunctionDef, ast.AsyncFunctionDef))
                                       and f.name.startswith('test_') for f in node.body))
            if looks_like_tests:
                dead.append((node.lineno, node.name))
        if dead:
            fail.append(
                '%s defines %d test class(es) AFTER unittest.main() (line %d) -- they are never '
                'collected when the file runs as a script, which is how `make test` and CI run '
                "it. Move the `if __name__ == '__main__':` block to the END of the file. First "
                'offender: %s at line %d.'
                % (os.path.relpath(path, REPO), len(dead), main_line, dead[0][1], dead[0][0]))


# The functions that take a PIXEL budget, and the parameter each takes it in. A width passed
# to one of these as a bare small integer is almost certainly a CHARACTER count left behind by
# the 2026-08-21 conversion -- see decisions.md -> "We wrapped on-map talk at 29 CHARACTERS".
PIXEL_WIDTH_FUNCS = {
    '_wrap_fe_lines': 'width',
    '_script_to_message': 'width',
    '_ch05_opening_body': 'width',
    '_ch05_opening_scene': 'width',
    '_ch05_scene_and_variant': 'width',
    '_emit_scene_beats': 'width',
}
# Below this, an integer is a character count wearing a pixel's clothes. The narrowest real
# budget in the game is the battle bubble's 143px; the widest character width ever used was 42.
PIXEL_WIDTH_FLOOR = 100


def _guarded_python_sources():
    """Every python source these two guards police: `tools/**`, RECURSIVELY.

    A non-recursive `tools/*.py` skipped `tools/inject/` and `tools/playtest/` outright --
    the very modules whose whole job is decomp files. Two things are exempt and
    both for the same stated reason: `build_campaign.py` and `tools/inject/` DO the patching,
    so naming a patched path is their function rather than a mistake, and `check.py` hosts the
    registry itself.
    """
    out = {}
    for path in sorted(glob.glob(os.path.join(REPO, 'tools', '**', '*.py'), recursive=True)):
        rel = os.path.relpath(path, REPO)
        base = os.path.basename(path)
        if base.startswith('test_') or base in ('build_campaign.py', 'check.py'):
            continue
        if rel.startswith('tools/inject/'):
            continue
        with open(path, encoding='utf-8') as fh:
            out[rel] = fh.read()
    return out


def check_wrap_widths_are_pixels(fail, sources=None, funcs=None):
    """Guard: no call site passes a CHARACTER count to a parameter that now means PIXELS.

    A parameter that changes NAME breaks every stale caller loudly. A parameter that changes
    MEANING breaks none of them: `_wrap_fe_lines(text, 29)` is valid Python before and after,
    the tests pass, and the only symptom is a scene wrapped to seven characters a line -- which
    is exactly what shipped in ch05's moose beat and ch03's narration before a whole-corpus
    diff caught it. No compiler and no language server can see this; it is a repo invariant.

    Reads the ARGUMENT BINDING (tools/callsites.py), not the text, so a width passed
    POSITIONALLY is caught -- the form that actually shipped, and the one no `grep width=`
    will ever find. A deliberate character width stays legal by SAYING so with `measure=len`
    (the lord-select card is a real 20-column panel drawn through its own font).
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import callsites

    funcs = PIXEL_WIDTH_FUNCS if funcs is None else funcs
    if sources is None:
        sources = _guarded_python_sources()

    # Resolve each signature ONCE from the file that defines it, then apply it everywhere.
    # Without this a call in another module has no local definition to bind its positional
    # arguments against -- and a positional width is precisely the form that shipped.
    injector = _injector()
    signatures = {}
    for f in funcs:
        where = injector.defining_file(f)
        signatures[f] = (callsites.signature(injector.read(where), f, where) if where else [])
    # An unresolvable signature switches positional binding OFF (scan falls back to arg0/arg1),
    # so the guard would quietly stop guarding exactly the form that shipped. Say so instead.
    for func, params in sorted(signatures.items()):
        if not params:
            fail.append('check_wrap_widths_are_pixels: %s is registered in PIXEL_WIDTH_FUNCS '
                        'but no injector file defines it, so its POSITIONAL widths '
                        'cannot be bound. Fix the name or drop the entry.' % func)

    for path, source in sources.items():
        for func, param in funcs.items():
            if not signatures.get(func):
                continue
            try:
                sites = callsites.scan(source, func, path, params=signatures[func])
            except callsites.ParseError:
                continue          # check_python_compiles owns syntax
            for site in sites:
                if site.kind != 'call' or site.bound.get('measure') == 'len':
                    continue
                raw = site.bound.get(param)
                if raw is None:
                    continue
                try:
                    value = int(raw, 0)
                except (TypeError, ValueError):
                    continue      # a named budget or an expression -- not a stale literal
                if value < PIXEL_WIDTH_FLOOR:
                    fail.append(
                        '%s:%d passes %s=%s to %s -- that is a CHARACTER count in a PIXEL '
                        'parameter. Use an fe8_talk_font budget, or pass measure=len if the '
                        'panel really is measured in characters.'
                        % (path, site.lineno, param, raw, func))


def check_vanilla_reads_come_from_head(fail, sources=None):
    """Guard: nothing reads a PATCHED decomp file from the working tree and calls it vanilla.

    `PATCHED_DECOMP_FILES` are rewritten in place by every build, so after any `make` they hold
    OUR campaign content under vanilla's own symbols and ids. A tool that opens one directly
    reports our own text back as the reference -- and it does so silently, formatted exactly
    like real evidence, which is what makes it worse than a tool that simply fails.

    It has bitten three times: `vanilla_scene.py` (fixed in `46f8b12`; #25 still owes an audit
    of every number mined before it), `difficulty.py` (which warns about it in prose beside its
    own reads), and a 2026-08-21 session that read the generated `events_info.s` and reasoned
    about our injected output as if it were vanilla. `inject.decomp.vanilla_decomp_text()` has
    existed the whole time and reads from HEAD; the only thing missing was anything making its
    use mandatory.
    """
    # Read the registry out of the injector's SOURCE rather than importing it. The
    # module pulls in portrait_tool -> PIL, which the lean `checks` CI job does not install,
    # and its siblings answer that by skipping -- but a guard that skips in CI is half a
    # guard, and this one exists precisely because the mistake it catches is silent.
    registry = ast.parse(_injector().def_source('PATCHED_DECOMP_FILES') or '',
                         'PATCHED_DECOMP_FILES')
    # Collect the STRING CONSTANTS in the assignment's subtree rather than literal_eval-ing
    # it: the registry is assembled by concatenation, so it is a BinOp and not a literal.
    patched = []
    for node in ast.walk(registry):
        if (isinstance(node, ast.Assign)
                and any(getattr(t, 'id', None) == 'PATCHED_DECOMP_FILES' for t in node.targets)):
            patched = [n.value for n in ast.walk(node.value)
                       if isinstance(n, ast.Constant) and isinstance(n.value, str)]
    if not patched:
        fail.append('check_vanilla_reads_come_from_head: could not read '
                    'PATCHED_DECOMP_FILES out of the injector -- the guard has nothing '
                    'to police and would pass vacuously.')
        return fail
    if sources is None:
        sources = _guarded_python_sources()

    # A tool may legitimately want the CURRENT tree -- the map editor has to see the maps WE
    # registered, not vanilla's. Saying so at the site is the price, exactly as `measure=len`
    # is for a character width: the marker turns a silent assumption into a claim someone
    # made on purpose and can be challenged on.
    for path, source in sources.items():
        lines = source.split('\n')
        for lineno, line in enumerate(lines, 1):
            if 'open(' not in line:
                continue
            # The marker may sit on the line, or in the comment block DIRECTLY above it --
            # the reason is usually a sentence or three, and forcing it onto the call line
            # would make the honest annotation the ugly one. Walking up only through
            # CONTIGUOUS comment lines is what stops it shadowing: a fixed N-line window lets
            # one honest annotation exempt every unmarked read for the next N lines.
            if 'CURRENT-TREE' in line:
                continue
            marked, i = False, lineno - 2
            while i >= 0 and lines[i].lstrip().startswith('#'):
                if 'CURRENT-TREE' in lines[i]:
                    marked = True
                    break
                i -= 1
            if marked:
                continue
            for rel in patched:
                if rel in line:
                    fail.append(
                        '%s:%d opens the PATCHED decomp file %s directly. After any build that '
                        'holds OUR text, not vanilla\'s -- read it through '
                        'inject.decomp.vanilla_decomp_text(), which reads HEAD.'
                        % (path, lineno, rel))
    return fail


def check_message_literals_are_registered(fail, source=None):
    """Guard: every bare-literal message id must be DISCOVERABLE and ATTRIBUTABLE.

    `injector_message_ids` finds an id by the NAME of the constant holding it, and #346's
    complaint is that a hex id at the `set_message_body` call site has no name to be found by.
    Twelve exist -- the prologue's eight and ch01's four -- and they reached the guards only
    because someone grepped for them once and hand-transcribed them into `PROLOGUE_LITERAL_MSGS`
    / `CH01_LITERAL_MSGS`. `hosts.literal_message_ids` now discovers them from source, which
    closes the DEADNESS half automatically: a block drawn over a bare literal is refused whether
    or not anyone wrote the id down.

    This check owns the DISCOVERY half only -- that the scan runs, finds what is there, and can
    name an owner for each hit. **OWNERSHIP is asserted at BUILD time**, by
    `inject.messages.assert_literals_are_claimed`, and deliberately not here. It was tried here
    first and the review of #356 killed it: `HOSTED_CHAPTER_MESSAGE_IDS` is written as
    generators, subscripts and splats (`*(msg for (_slot, msg, _boxes, _what) in
    CH05_OPENING_SLOTS)`, `CH05_ARRIVAL_SLOT[1]`, `CH04_VILLAGE_MSG` from a tuple-unpacked
    assignment), so a hand-rolled static evaluator of it was wrong in BOTH directions --
    it missed ch04's 0x9C3/0x9C6 and so would have demanded a registration that makes
    `assert_message_ids_unique` exit, and it over-collected ch05's box counts and so passed a
    literal 0x13 that nothing claimed. At build time the dict is a real Python object and the
    answer is exact. **Do not re-implement the registry statically; import it where it is real.**

    Reads the injector's SOURCE and never imports it (no Pillow in the lean `checks` job),
    through the stdlib-only `inject.hosts` -- the same route check_hosted_chapters_declared
    takes for the host-slot registry.
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    try:
        from inject import hosts
        import callsites
    except Exception as exc:                      # pragma: no cover - import guard
        fail.append('check_message_literals_are_registered: inject.hosts does not import: %s'
                    % exc)
        return fail
    finally:
        sys.path.remove(os.path.join(REPO, 'tools'))

    live = source is None
    try:
        literals = hosts.literal_message_ids(source=source)
    except (ValueError, SyntaxError, callsites.ParseError) as exc:
        fail.append('check_message_literals_are_registered: cannot scan the injector: %s'
                    % exc)
        return fail

    # A scan that finds nothing and a tree with nothing to find look identical from outside --
    # the shape decisions.md 2026-09-02 names. There are bare literals on main today; zero means
    # the scan broke, not that the campaign stopped writing them.
    if live and not literals:
        fail.append('check_message_literals_are_registered: found NO bare message-id literal '
                    'in the injector. There are some, so the scan is broken and the '
                    'guard would pass vacuously.')
        return fail

    for lit in literals:
        if lit.chapter is None:
            # No injector encloses it, so nothing can say whose id it is -- and the build-time
            # ownership assertion has no chapter to check it against either.
            fail.append(
                '%s:%d writes message 0x%X as a BARE LITERAL outside every '
                'injector, so no chapter can claim it and `assert_literals_are_claimed` cannot '
                'see it. Move it inside its injector, or hold the id in a named constant.'
                % (os.path.relpath(lit.path, REPO) if lit.path and os.path.isabs(lit.path)
                   else lit.path or '<source>', lit.lineno, lit.msg_id))
    return fail


def check_handoff_only_on_main(fail):
    """HANDOFF.md is live state and live state is global -- author it on main, never on a
    feature branch. See the block comment above for the incident this encodes."""
    state, detail = _handoff_branch_state()
    if state == 'diverged':
        fail.append(
            '%s %s. Live state is global and belongs on main -- a branch copy silently '
            'overwrites main\'s when it merges (this cost us ch04\'s state on 2026-07-30). '
            'Never copy main\'s file onto the branch (`git checkout main -- %s`): main\'s '
            'next refresh trips the guard again, and each copy is another branch commit of it '
            '(Nicolas, 2026-10-29; ADR 0390). Refresh HANDOFF on main, never on the branch.'
            % (HANDOFF_FILE, detail, HANDOFF_FILE))
    elif state == 'unknown':
        print('  note: HANDOFF branch guard skipped -- %s' % detail)


def _lane_of(name):
    if 'content' in name:
        return 'content'
    if 'pipeline' in name:
        return 'pipeline'
    return None


def _current_lane():
    """This worktree's lane. Branch first -- the `inst/<track>` branch is inherently
    per-worktree, so it self-identifies even though .git/config is shared. In a CI pull
    request the branch is detached, so GITHUB_HEAD_REF (the PR source branch) is used.
    `manchego.lane` is the explicit fallback (e.g. the primary checkout during bootstrapping)."""
    head_ref = os.environ.get('GITHUB_HEAD_REF', '')       # set only in a CI PR
    if head_ref.startswith('inst/'):
        return _lane_of(head_ref)
    branch = _git(['rev-parse', '--abbrev-ref', 'HEAD'])
    if branch.startswith('inst/'):
        return _lane_of(branch)
    lane = _git(['config', 'manchego.lane'])
    return lane if lane in ('pipeline', 'content') else None


def _diff_names(base):
    return [l for l in _git(['diff', '--name-only', base, 'HEAD']).splitlines() if l.strip()]


def _changed_files():
    """Files to check: staged (pre-commit), else the diff vs the base. In a CI pull request
    that base is origin/<GITHUB_BASE_REF>; on a local inst/* branch it's the merge-base with
    main. Empty on main with nothing staged -> the guard no-ops on the integration tree."""
    staged = [l for l in _git(['diff', '--cached', '--name-only']).splitlines() if l.strip()]
    if staged:
        return staged
    base_ref = os.environ.get('GITHUB_BASE_REF', '')       # set only in a CI PR
    if base_ref:
        base = _git(['merge-base', 'HEAD', 'origin/' + base_ref]) or 'origin/' + base_ref
        return _diff_names(base)
    branch = _git(['rev-parse', '--abbrev-ref', 'HEAD'])
    if branch.startswith('inst/'):
        base = _git(['merge-base', 'HEAD', 'origin/main']) or _git(['merge-base', 'HEAD', 'main'])
        if base:
            return _diff_names(base)
    return []


def check_lane_ownership(fail):
    """ADVISORY since 2026-06-24 (feature-flow, decisions.md -> Coordination model): NOT a gate.
    Fixed lanes were retired because features routinely span the engine/content seam (e.g. an
    anim capture = its record* scenario + the sandbox build it fires on), and a hard glob block
    sawed such a feature in half. So this no longer fails -- it just surfaces, on a legacy
    `inst/<track>` branch, that a change touches the other desk's historical files, so the PR
    review names the cross-desk contract. The HARD invariants are the engine patch series
    (engine/patches/, applied whole or not at all) and check_engine_campaign_agnostic; desk
    ownership is reviewed at the PR. The glob map (above) is the seed
    of the desk map. Dormant on `feat/*` branches (no lane), which is the steady state."""
    for path, owner in _lane_violations(_current_lane(), _changed_files()):
        print('  note: %s is historically %s-side -- if this PR spans desks, name the contract in review'
              % (path, owner))


def check_every_gate_is_registered(fail):
    """Every `check_*` defined in this file is in `CHECKS` (#372).

    A check defined but left out of the list never runs, and nothing says so -- it is
    indistinguishable from a check that passes. That is how
    `check_tile_changes_outlive_the_retarget` shipped: it executed only as a side effect of
    `check_tests_pass` re-invoking its own test file, which no-ops when `fireemblem8u/src` is
    absent, i.e. exactly the lightweight CI job it existed to protect.

    Four checks answer this question with a hand-written registration test of their own. The
    other 35 answered nothing, and writing 35 more would be the wrong shape; hoisting the
    list to a module-level `CHECKS` is what makes it answerable once, here, for all of them.

    `def check_*` in this file IS a gate -- the convention the module docstring states -- so a
    helper that is not one belongs under a different name, and gets told so by this guard.
    """
    registered = {c.__name__ for c in CHECKS}
    for name, obj in sorted(globals().items()):
        if (name.startswith('check_') and callable(obj)
                and getattr(obj, '__module__', None) == __name__
                and name not in registered):
            fail.append('%s is defined but not in CHECKS, so `make check` never runs it -- '
                        'add it to the tuple (a check nothing runs cannot fail)' % name)


CANARY_FILE = 'tools/test_check_canaries.py'


def _canary_registry():
    """({checks with a canary}, {checks declared uncanaried}) read out of CANARY_FILE by AST.

    AST, not import: the canaries import build_campaign's world, and this runs on the lean
    `checks` CI job, which has none of it."""
    with open(os.path.join(REPO, CANARY_FILE), encoding='utf-8') as fh:
        tree = ast.parse(fh.read(), CANARY_FILE)
    found = {}
    for node in tree.body:
        if (isinstance(node, ast.Assign) and len(node.targets) == 1
                and isinstance(node.targets[0], ast.Name)
                and node.targets[0].id in ('CANARIES', 'UNCANARIED')
                and isinstance(node.value, ast.Dict)):
            found[node.targets[0].id] = {k.value for k in node.value.keys
                                         if isinstance(k, ast.Constant)}
    if 'CANARIES' not in found:
        raise ValueError('%s has no literal CANARIES dict' % CANARY_FILE)
    return found['CANARIES'], found.get('UNCANARIED', set())


def check_every_gate_has_a_canary(fail):
    """Every registered check proves it can FAIL (#407).

    A guard that passes by checking nothing looks exactly like one that passes because the
    tree is clean -- #405's camera check, #401's MS_* walk, the fingerprint's first cut. Each
    registered check carries a canary in CANARY_FILE: the real check, run with one input
    doctored bad, which must produce a named failure. `test_check_canaries.py` RUNS them;
    this makes sure a new check cannot skip having one, including on the lean CI job."""
    try:
        canaried, excused = _canary_registry()
    except (OSError, SyntaxError, ValueError) as exc:
        fail.append('check_every_gate_has_a_canary: cannot read the canary registry: %s' % exc)
        return
    names = {c.__name__ for c in CHECKS}
    for name in sorted(names - canaried - excused):
        fail.append('%s has no canary in %s -- add one that doctors a real input and names the '
                    'failure it must produce, or declare it in UNCANARIED with the reason. A '
                    'check never watched failing cannot be told apart from one that checks '
                    'nothing.' % (name, CANARY_FILE))
    for name in sorted((canaried | excused) - names):
        fail.append('%s registers a canary for %s, which is not a registered check'
                    % (CANARY_FILE, name))


def check_build_workflow_filters_agree(fail):
    """build.yml's two `paths-ignore` lists must be identical, and must stay an allowlist.

    GitHub Actions does not support YAML anchors, so the list of inert docs is written twice
    -- once under `push`, once under `pull_request`. Two copies of one decision is the shape
    this repo keeps getting bitten by, and here the failure is silent in the worst direction:
    if the `pull_request` copy gained an entry the `push` copy lacks, a PR would skip the ROM
    build and the merge to main would run it, so the build breaks on main having been green
    on the PR.

    Also refuses a broad `**.md`. The filter is safe only because it names files nothing
    derives from; `docs/scenes/` is a GENERATED book that tools/test_scene_preview.py diffs,
    and a glob would skip the test that polices it (#382).
    """
    import yaml
    path = os.path.join(REPO, '.github', 'workflows', 'build.yml')
    if not os.path.exists(path):
        fail.append('.github/workflows/build.yml is missing -- the ROM build has no workflow')
        return
    with open(path, encoding='utf-8') as fh:
        wf = yaml.safe_load(fh)
    # PyYAML parses the `on:` key as the boolean True (YAML 1.1), which is why this reads
    # `wf[True]` rather than wf['on'].
    triggers = wf.get(True) or wf.get('on') or {}
    push = (triggers.get('push') or {}).get('paths-ignore')
    pull = (triggers.get('pull_request') or {}).get('paths-ignore')
    if push is None or pull is None:
        fail.append('build.yml: both push and pull_request need a paths-ignore list '
                    '(one without the other means main and PRs disagree about what to build)')
        return
    if push != pull:
        only_push = [p for p in push if p not in pull]
        only_pull = [p for p in pull if p not in push]
        fail.append('build.yml: push/pull_request paths-ignore disagree -- push-only %s, '
                    'pull-only %s. A PR and its merge must build the same things.'
                    % (only_push or 'none', only_pull or 'none'))
    broad = [p for p in push if '**' in p or p.strip() in ('*.md', 'docs/')]
    if broad:
        fail.append('build.yml: paths-ignore must name inert files, not globs -- %s would '
                    'also skip generated docs (docs/scenes/) whose tests live in the job '
                    'being skipped' % broad)


def check_decision_records_wellformed(fail):
    """Every docs/decisions/ and docs/research/ file parses, and its id is unique and matches
    its filename.

    The corpus is the source of truth now, so a malformed ADR is a decision that silently
    stops being indexed -- the same failure as a check that is defined but never registered.
    Cheap to hold: ids come from the filename, so the only way to collide is to hand-copy a
    file and forget to renumber, which is exactly what people do (#384).
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import gen_decisions_index as gen

    for coll in (gen.DECISIONS, gen.RESEARCH):
        _records_wellformed(fail, gen, coll)


def _records_wellformed(fail, gen, coll):
    """check_decision_records_wellformed for one indexed folder (docs/decisions/, docs/research/)."""
    seen = {}
    try:
        records = gen.adrs(coll)
    except Exception as exc:
        fail.append('docs/%s/: a record could not be parsed -- %s' % (coll.name, exc))
        return
    for rec in records:
        name = rec['path'].split('/')[-1]
        if not rec.get('title'):
            fail.append('%s has no title in its front matter' % name)
        if not rec.get('section'):
            fail.append('%s has no section, so the index cannot place it' % name)
        ident = rec.get('id')
        if not isinstance(ident, int):
            fail.append('%s has a non-integer id (%r) -- YAML reads 0009 as a string and '
                        '0001 as octal, so ids are written unpadded' % (name, ident))
            continue
        if '%04d' % ident != name.split('-')[0]:
            fail.append('%s declares id %d, which its filename does not match' % (name, ident))
        if ident in seen:
            fail.append('id %d is used by both %s and %s' % (ident, seen[ident], name))
        seen[ident] = name

    notes = gen.section_notes(coll)
    known = set(coll.sections) | {r.get('section') for r in records}
    for section in notes:
        if section not in known:
            fail.append('a section note claims section %r, which no %s uses and its '
                        'section list does not name' % (section, coll.column))


def check_decision_citations_resolve(fail):
    """A `decisions.md -> "Some Title"` pointer must name something that exists.

    The repo cites decisions by prose title in 29 places, and before #384 there was no way to
    validate one: the target was a sentence somewhere inside a 728 KB file. Now that decisions
    are records with front matter, the set of legal citation targets is enumerable, so the
    pointers become machine-checked instead of hopeful.

    This gate exists because a review caught the author of #386 adding a pointer to
    "Always use the decomp" -- a title that has never existed anywhere in this repo. Nothing
    would have caught it, and the surrounding pointers it was copied from had themselves gone
    stale across the #384 split (#386).

    Resolution is a full-text search over the records, not a structural match. Pointers name
    titles, bold sub-phrases and plain prose interchangeably -- "Playtest runs are the most
    expensive thing in this repo" is body text in 0232 -- and every attempt to enumerate the
    legal targets structurally produced false positives on good pointers. A gate that cries
    wolf is worse than no gate, so this asks only: does the cited phrase appear anywhere in
    docs/decisions/?
    """
    sys.path.insert(0, os.path.join(REPO, 'tools'))
    import gen_decisions_index as gen

    def norm(text):
        return re.sub(r'[^a-z0-9]+', ' ', (text or '').lower()).strip()

    corpus = gen.citation_corpus()
    pat = re.compile(r'decisions\.md`?\s*(?:->|\u2192)\s*[*_"\u201c]*'
                     r'([^"\u201d\n*_;]{12,120})')
    decisions_dir = os.path.join(REPO, 'docs', 'decisions') + os.sep
    for d in _docs() + _handwritten_sources():
        if d.startswith(decisions_dir):
            continue          # records cite each other by relative link, not by this form
        with open(d, encoding='utf-8') as fh:
            text = fh.read()
        for m in pat.finditer(text):
            raw = m.group(1).strip().rstrip('.,`')
            # A citation runs into the sentence that follows it ("Coordination model. The
            # operating rules:"), and titles legitimately contain ':' so truncating on
            # punctuation would break them. Instead accept the pointer if ANY leading
            # phrase of it resolves -- shortest sensible prefix wins.
            words = norm(raw).split()
            if not words:
                continue
            # The probe must match a target from its START, not merely appear somewhere
            # inside one. Substring-anywhere was too loose: "a decision that was never
            # written down" resolved against some target's middle, so the gate could not
            # fail. Prefix matching still handles the real cases -- "Working Conventions"
            # against the section "Working Conventions (Definition of Done)".
            resolved = False
            probed = False
            # Two words is the floor -- "Working Conventions" is a real target -- but the
            # probe must still be 16+ characters, which suppresses regex artifacts like
            # "the 2026-07-23" without suppressing a short real section name.
            for n in range(len(words), 1, -1):
                probe = ' '.join(words[:n])
                if len(probe) < 16:
                    break
                probed = True
                if probe in corpus:
                    resolved = True
                    break
            # A pointer too short to probe is one this gate CANNOT check -- "Two arms of one"
            # is a capture truncated out of a real title. Saying nothing is correct; reporting
            # it would be a check claiming a result it never computed (#372's lesson).
            if resolved or not probed:
                continue
            fail.append('%s cites decisions.md -> %r, which names no title, heading or '
                        'phrase appearing anywhere in docs/decisions/'
                        % (os.path.relpath(d, REPO), m.group(1).strip()[:70]))


# The authoritative gate list: one check_* per gate, run through run_checks() and never a
# bare loop (#372).
CHECKS = (
    check_python_compiles, check_lua_chunks_load, check_lua_local_headroom,
    check_hosted_chapters_declared, check_tests_pass, check_yaml_parses, check_chapter_status,
    check_chapter_location, check_recruits_have_unit_files, check_unit_faces_bound,
    check_chapter_deployment_schema, check_chapter_yaml_schema,
    check_personal_line_injection_routes,
    check_injector_source_has_one_reader,
    check_tile_changes_outlive_the_retarget, check_playtest_matrix,
    check_rom_configs_reach_the_build, check_decomp_git_calls_strip_the_env,
    check_no_shadowed_definitions, check_no_chapter_copies_of_shared_jobs,
    check_gate_chapter_window, check_declared_cases, check_chapter_lua_facts,
    check_rescue_targets, check_rescue_fuse_forecast,
    check_documented_tileset, check_harness_local_ratchet, check_verdict_scenarios_are_guarded,
    check_no_hardcoded_symbol_addresses, check_tool_refs_exist, check_no_dead_concepts,
    check_prose_names_manchego_stars,
    check_campaign_declares_no_chapter_list, check_skip_claims_name_a_live_test,
    check_one_tileset_default,
    check_generated_indexes_fresh,
    check_purple_bank_blankers_known, check_engine_campaign_agnostic, check_save_layout_stable,
    check_every_test_actually_runs,
    check_wrap_widths_are_pixels, check_vanilla_reads_come_from_head,
    check_build_workflow_filters_agree, check_decision_records_wellformed,
    check_decision_citations_resolve,
    check_message_literals_are_registered, check_handoff_only_on_main, check_lane_ownership,
    check_every_gate_is_registered, check_every_gate_has_a_canary,
    check_map_sidecar_routes_agree,
)


def run_checks(checks, fail=None):
    """Run every check, containing a crash to the check that crashed (#372).

    Before this, main() ran the list in a bare loop: one check raising took down the whole
    drift guard and every check behind it, with a raw traceback and an exit that named
    nothing. That is what made a wrong assumption inside any one guard severe -- five review
    rounds on #371 each found a defect in code written to make ONE check defensive, because
    with no isolation every guard is load-bearing for the entire gate.

    The call, made on #372 before the loop was written, because it sets `make check`'s exit
    semantics: an errored check goes into `fail`. A check that could not run is not a check
    that passed, and the alternative -- print and continue -- is the silently-green gate that
    #371 kept hitting. `fail` gets one scannable line; the traceback goes to stderr, where it
    stays fixable without burying the report. BaseException is deliberately NOT caught: a
    Ctrl-C is the operator talking, not a check failing.
    """
    fail = [] if fail is None else fail
    for check in checks:
        try:
            check(fail)
        except Exception as exc:
            traceback.print_exc()
            # Flattened: a SyntaxError's str() is multi-line, and `fail` prints as a bullet
            # list.
            detail = ' '.join(('%s: %s' % (type(exc).__name__, exc)).split())
            fail.append('%s could not run -- %s (traceback on stderr). A check that cannot '
                        'run is not a check that passed.' % (check.__name__, detail))
    return fail


def main():
    fail = run_checks(CHECKS)
    if fail:
        print('DRIFT (%d):' % len(fail))
        for f in fail:
            print('  - ' + f)
        return 1
    print('drift check: clean')
    return 0


if __name__ == '__main__':
    sys.exit(main())
