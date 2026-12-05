---
id: 509
title: "A cut enemy phase is the real game with other dice"
date: "2026-12-05"
section: "Combat System"
issues: [764, 510]
---

# A cut enemy phase is the real game with other dice

**Decided (2026-12-05, #764).** A plan may be judged by playing the game's own enemy phase from a
saved state with its showing cut, then loading the state back. The cut is `INSPECT.skippedPhase`
(harness.lua), measured by `PT_SKIPCHECK=1` (`INSPECT.skipCheck`, `INSPECT.phaseWatch`), which plays
every enemy phase cut, rewinds, plays it in full and logs both boards, frames and dice:
- every proc's wait (proc_sleepTime) is cut to one frame;
- every unit walks at the game's own fast-walk speed (MuProc.fast_walk_b);
- A and Start are held, as a player rushing the phase holds them (top walk speed; the AI target
  cursor ends at once, cp_perform.c AiTargetCursor_Main);
- a battle goes from its setup straight to its end script (ProcScr_MapAnimBattle's round loop,
  read off the script, to ProcScr_MapAnimEnd): no round is shown, and the game applies the result
  as it always does.

**Measured** (vanilla Ch19 s4009 attempt 1, turns 1 to 4, tags `t764c` to `t764f`):

| enemy phase | full frames | cut frames | same board |
|---|---|---|---|
| turn 1 | 3,924 | 1,834 | yes |
| turn 2 | 4,289 | 1,892 | yes |
| turn 3 | 4,631 | 2,396 | 5 reds' HP differ by 1 to 2 |
| turn 4 | 5,491 | 2,739 | yes |

A full phase is 1.8 to 3.1 s of CPU with the harness reading the screen each frame (runs `t764a`
and `t764c`, before the dice count's breakpoints, which slow a `PT_SKIPCHECK` run). Of its frames,
the battle display holds about 44%, units walking 22%, the AI deciding 19%, the camera 9%, the
phase banner 3%. The bot's imagined phase (the sandbox's judged phase) is about 760 frames.

**Why the other dice are acceptable.** Turn 3's two versions drew from the same callers, but the
full one drew once more: 632 draws against 631, and the caller whose count differs is
GenerateBestMovementScript (44 against 43), which picks among equally short paths. That one draw shifted every later roll, and the reinforcements that
arrived at the phase's end (four of the five units; the fifth, 152, was already on the board)
rolled other stats. Which of its callers made the extra call is untested (the reinforcements' scripted
moves, muctrl.c, are the lead). The cut phase runs the game's whole logic, so it is a real game with a
different roll; a judge that plays each plan several times, with different dice, samples the same
odds either way.

**What it costs.** Four finalist plans played with four dice each is 16 phases, 30,000 to 45,000
frames a decision: an estimate of 1.5 to 2 times today's planning frames a turn. The cut phase's
own CPU was not timed (the dice count's breakpoints slow the run that measured it).
