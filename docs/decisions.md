# Design Decisions — Manchego Stars

> These decisions are **settled**. Do not re-open them without a strong reason.
>
> **This file is GENERATED.** Each decision is one file under `docs/decisions/`;
> this is the index. Add or edit the ADR, then regenerate:
> `python3 tools/gen_decisions_index.py`. `tools/check.py` fails if it is stale.

540 decisions. Read this index, then open the two or three you need — the whole
set is ~197,000 tokens and no session has ever needed all of it at once.

**Contents:** [Engine & Tech Stack](#engine-tech-stack) · [Documentation Model](#documentation-model) · [Working Conventions (Definition of Done)](#working-conventions-definition-of-done) · [Combat System](#combat-system) · [Weapon & Magic Systems](#weapon-magic-systems) · [Economy](#economy) · [Distribution & Scope](#distribution-scope) · [Art & Audio](#art-audio) · [Class Mapping & Promotions](#class-mapping-promotions) · [Story & Dialogue](#story-dialogue) · [Operational Gotchas (durable)](#operational-gotchas-durable) · [Open Questions (not yet decided)](#open-questions-not-yet-decided)

---

## Engine & Tech Stack

| | decision | date | issues |
|---|---|---|---|
| `0001` | [Base game: FE8 Sacred Stones (US) decomp (fireemblem8u)](decisions/0001-base-game-fe8-sacred-stones-decomp.md) | May 2026 | — |
| `0002` | [Compiler: agbcc (GCC 2.95.1)](decisions/0002-compiler-agbcc.md) | May 2026 | — |
| `0003` | [Engine/content split: engine in C (reusable), campaign data in YAML (swappable)](decisions/0003-engine-content-split-engine-in-c-campaign-data-in.md) | May 2026 | — |
| `0004` | [Tooling language: Python everywhere. NOT TypeScript.](decisions/0004-tooling-language-python-everywhere-not-typescript.md) | 2026-06-04 | — |
| `0005` | [Content injection is decomp-native — edit the decomp's own source, NOT Event Assembler.](decisions/0005-content-injection-is-decomp-native-edit-the-decomp-s.md) | 2026-06-04 | — |
| `0006` | [Injection is idempotent: a byte-identical re-emit rewinds the file's mtime, so make skips it.](decisions/0006-injection-is-idempotent-a-byte-identical-re-emit-rewinds.md) | 2026-07-30 | #24 |
| `0007` | [Text injection has a terminator-parity gotcha (the reset's "Huffman corruption").](decisions/0007-text-injection-has-a-terminator-parity-gotcha.md) | 2026-06-04 | #46 |
| `0008` | [Card/name text from YAML must be ASCII-folded before FE8 encoding — name_message_body does it centrally.](decisions/0008-card-name-text-from-yaml-must-be-ascii-folded.md) | 2026-06-25 | — |
| `0009` | [Test-chapter spawn = vanilla Ch1 map stripped to a sandbox (not a hand-authored chapter).](decisions/0009-test-chapter-spawn-vanilla-ch1-map-stripped-to-a.md) | 2026-06-04 | — |
| `0010` | [Non-LORD-class lords need engine guards (the prologue "garbage-band" crash).](decisions/0010-non-lord-class-lords-need-engine-guards.md) | 2026-06-09 | — |
| `0011` | [Chapter injection rides shared module-level helpers, not per-chapter nested copies (#104/#105).](decisions/0011-chapter-injection-rides-shared-module-level-helpers-not-per.md) | 2026-07-02 | #104 #105 |
| `0012` | [Chapter deployment schema: ONE shape, gated (#107).](decisions/0012-chapter-deployment-schema-one-shape-gated.md) | 2026-07-02 | #107 |
| `0013` | [A retile inherits vanilla's terrain; the tileset's terrain table is ours to author (#25).](decisions/0013-a-retile-inherits-vanilla-s-terrain-the-tileset-s.md) | 2026-08-07 | #25 |
| `0014` | [A vanilla layout's tileset is resolved, never inferred from asset-table position (#25).](decisions/0014-a-vanilla-layout-s-tileset-is-resolved-never-inferred.md) | 2026-08-07 | #25 |
| `0015` | [A tileset's unused slots are declared by TERRAIN_NONE, not by a filler colour (#25).](decisions/0015-a-tileset-s-unused-slots-are-declared-by-terrainnone.md) | 2026-08-07 | #25 |
| `0016` | [Tileset vendoring is a one-command import; Ch3's cave tileset is cave-interior (#40).](decisions/0016-tileset-vendoring-is-a-one-command-import-ch3-s.md) | 2026-07-02 | #40 |
| `0327` | [A reskin says where it is worn, and the harness reads the injector's ids](decisions/0327-a-reskin-says-where-it-is-worn.md) | 2026-10-04 | #26 #347 |
| `0328` | [Our battle anims link past the 16MB image, in their own object](decisions/0328-our-battle-anims-link-past-the-16mb-image.md) | 2026-10-04 | #26 |
| `0344` | [A unit's art and its items each have one resolver](decisions/0344-a-unit-s-art-and-its-items-each-have-one-resolver.md) | 2026-10-14 | #491 #487 |
| `0349` | [Every retile is held to its donor's terrain on every run, flips included](decisions/0349-every-retile-is-held-to-its-donor-s-terrain.md) | 2026-10-15 | #495 |
| `0377` | [A game fact comes from the game's own code; re-deriving one needs a written reason](decisions/0377-a-game-fact-comes-from-the-games-own-code.md) | 2026-10-29 | #510 |

---

## Documentation Model

| | decision | date | issues |
|---|---|---|---|
| `0017` | [Three tiers; a per-chapter fact lives in exactly one place (the YAML)](decisions/0017-three-tiers-a-per-chapter-fact-lives-in-exactly.md) | 2026-05-31 | — |
| `0018` | [Chapter cadence taxonomy (the cadence: field)](decisions/0018-chapter-cadence-taxonomy.md) | 2026-05-31 | — |
| `0019` | [Playtest test-chapter build (make TESTCH=1)](decisions/0019-playtest-test-chapter-build.md) | 2026-06-23 | — |
| `0284` | [A decision is a FILE, and decisions.md is the index over them](decisions/0284-a-decision-is-a-file-and-decisions-md-is.md) | 2026-09-17 | #384 |
| `0289` | [campaign.yaml declares what the BUILD reads, and it is scanned like any other doc](decisions/0289-campaign-yaml-declares-what-the-build-reads.md) | 2026-09-17 | #30 |
| `0347` | [The wiki is a GitHub Pages site CI deploys from main](decisions/0347-the-wiki-is-a-github-pages-site-ci-deploys-from-main.md) | 2026-10-15 | #486 #493 |
| `0348` | [A chapter is complete when Nicolas signs it off](decisions/0348-a-chapter-is-complete-when-nicolas-signs-it-off.md) | 2026-10-15 | #493 |
| `0371` | [Research is kept as records under docs/research/, indexed like the decisions](decisions/0371-research-is-records-indexed-like-decisions.md) | 2026-10-27 | #510 |

---

## Working Conventions (Definition of Done)

**Why this section exists:** the project drifted because the plan was written up front,
then implementation pivoted (Python not TS, decomp-native not Event Assembler, stock
classes not homebrew) and the canonical docs/issues were never reconciled. The same
fact lived in CLAUDE.md, PRD.md, README, rules-mapping, decisions.md, and GitHub, so
no update ever propagated. These conventions keep a single source of truth.

**Single source of truth — link, don't restate.** Each fact lives in exactly one place:
- *Settled decisions & rationale* → this file (`decisions.md`).
- *Per-chapter facts* → chapter YAML → generated `CHAPTERS.md`. *Unit facts* → unit YAML → `CLASSES.md`.
- *Work backlog* → GitHub issues (milestones M0–M4).

**HANDOFF.md is authored on `main` only (2026-07-30).** Gated by
`check.py check_handoff_only_on_main`; a branch leaves it untouched. A branch that drifts is
undone by how it drifted, never synced by copying main's file (ADR 0390). Refresh it on main
*after* a merge, never on the branch.

*Why it needed a gate rather than a habit.* HANDOFF describes **global** live state, but it
is a tracked repo-root file — so every branch and worktree gets a private copy that quietly
stops describing the project and starts describing *the project as that branch last saw it*.
Merge the branch and the stale copy overwrites main's. With one short-lived branch at a time
this never surfaced: every HANDOFF commit before 2026-07-21 landed on main. Two long-lived
parallel branches (ch04 and ch05, nine days) made divergence certain, and the last merge won
regardless of which copy was newer. The ch05 merge put ch04 back to a "WIP checkpoint" four
committed stages out of date; it was only caught because `git pull` refused to clobber an
unrelated local edit.

This is the same root cause as *"feature-flow only works if each feature LANDS before the
next starts"* (below), showing up in a file instead of a rebase — and it had **already been
caught once**, on 2026-07-21, with the mitigation "keep the copies in sync". That is a
memory, not a control, and it failed nine days later. Hence a check: the guard passes the
two states that are actually safe (untouched — git's 3-way merge keeps main's version; or
byte-identical to main's tip, tolerated but never the advised fix, ADR 0390) and
fails only a branch carrying live state it does not own. It reports *skipped* rather than
*violated* when it cannot see a base, because a guard that cries wolf gets bypassed.
- *Live state* → the single **`HANDOFF.md`** (one trunk, feature-flow — the per-track handoffs were retired 2026-06-24); `/handoff` refreshes it in place. Keep it lean: live Now/Next + gotchas + pointers, no per-session history (that's `git log` + closed issues). *Vision/pitch* → `PRD.md` (no specifics that live elsewhere).
- `CLAUDE.md` is lean **operating instructions + pointers**, not a fact store (a bloated CLAUDE.md gets ignored). If a fact belongs in two docs, one of them should link instead.

**Record decisions when made.** Any change that alters architecture, scope, tooling, or a
settled rule gets a dated entry here in the same session — ADR-style, while context is
fresh. Don't leave it in chat or agent memory only.

| | decision | date | issues |
|---|---|---|---|
| `0020` | [Definition of Done for a change:](decisions/0020-definition-of-done-for-a-change.md) | 2026-06-04 | — |
| `0021` | [Process: the superpowers workflow layers ON TOP of this knowledge architecture (not a replacement).](decisions/0021-process-the-superpowers-workflow-layers-on-top-of-this.md) | 2026-06-19 | — |
| `0022` | [Delivery model: chapters ship as vertical slices through a CD pipeline.](decisions/0022-delivery-model-chapters-ship-as-vertical-slices-through-a.md) | 2026-06-19 | — |
| `0023` | [Parallel work model: per-instance git worktrees for build isolation, not branch-per-track.](decisions/0023-parallel-work-model-per-instance-git-worktrees-for-build.md) | 2026-06-19 | — |
| `0024` | [Engine/content file seam: the 5 campaign-agnostic engine hooks live in tools/inject/, not build_campaign.py.](decisions/0024-engine-content-file-seam-the-5-campaign-agnostic-engine.md) | 2026-06-19 | — |
| `0025` | [/code-review is the review step, and the author never reviews their own PR](decisions/0025-code-review-is-the-review-step-and-the-author.md) | 2026-09-02 | — |
| `0026` | [Boot decision localized; bows need a min-range in playtest targeting (the first feature-flow feature).](decisions/0026-boot-decision-localized-bows-need-a-min-range-in.md) | 2026-06-24 | — |
| `0027` | [Ch2 load-test: automate the STRUCTURAL half in the harness; the PACING half stays human.](decisions/0027-ch2-load-test-automate-the-structural-half-in-the.md) | 2026-06-25 | — |
| `0028` | [Clear-bot pathing: BFS march + multi-range + stall watchdog landed; #60 still open on boss-breach.](decisions/0028-clear-bot-pathing-bfs-march-multi-range-stall-watchdog.md) | 2026-06-25 | #60 |
| `0029` | [(a) tools/check.py runs in CI's checks job, which installs pyyaml and nothing else.](decisions/0029-tools-check-py-runs-in-ci-s-checks-job.md) | 2026-08-06 | #237 #239 #240 #241 |
| `0285` | [Context is the budget, and the expensive thing is what enters it early](decisions/0285-context-is-the-budget-and-it-is-quadratic.md) | 2026-09-17 | #386 |
| `0288` | [Review the WRITTEN surface, and price effort per PR](decisions/0288-review-the-written-surface-not-the-generated-bulk.md) | 2026-09-17 | #391 |
| `0291` | [A guard that SKIPS declares who covers it, and the declaration is checked](decisions/0291-a-skip-message-is-a-declaration-not-a-sentence.md) | 2026-09-17 | #379 |
| `0296` | [A DEAD_CONCEPTS pattern is keyed on the UNIT, not on the sentence that happened to survive](decisions/0296-a-dead-concept-pattern-is-keyed-on-the-unit-not-the-sentence.md) | 2026-09-18 | #393 #298 #311 |
| `0298` | [Every registered check proves it can FAIL, against the real tree with one input doctored](decisions/0298-every-registered-check-proves-it-can-fail.md) | 2026-09-30 | #407 |
| `0390` | [One checkout, one writer; a branch's HANDOFF drift is undone, never synced](decisions/0390-one-checkout-one-writer-and-handoff-drift-is-undone.md) | 2026-11-04 | #572 |
| `0393` | [Agent teams: only for a named reason, one writer per slice, seams agreed first, models by judgement](decisions/0393-agent-teams-only-for-a-named-reason.md) | 2026-11-07 | #577 #510 |
| `0430` | [A bot PR proves its fix with one failing test and one replay; games are played per batch of fixes](decisions/0430-a-bot-pr-proves-its-fix-with-one-failing-test-and-one-replay.md) | 2026-11-19 | #640 #510 |
| `0438` | [The game's end is a won chapter](decisions/0438-the-games-end-is-a-won-chapter.md) | 2026-11-21 | #696 #510 |

---

## Combat System

> **2026-05-28 — Combat resolution reverted to vanilla FE.** The earlier "Hybrid
> d20/FE" decision (May 2026) is **superseded**. For playability the combat *rules*
> stay vanilla FE8 (hit%/avoid/might, FE crit, FE doubling); **D&D is flavor only**.
> The d20 survives at most as a **cosmetic flourish on a crit**, never as the
> resolution system. **AC, saving throws, and advantage/disadvantage are dropped**
> as mechanics (see below). Rationale (Nicolas): "the rules need to stay FE or the
> game won't play the same" — the FE-strictness spine. The four implementation
> sub-questions were ratified by Nicolas on 2026-05-28: d20 = cosmetic-crit-only,
> saves dropped, AC dropped, advantage dropped.

| | decision | date | issues |
|---|---|---|---|
| `0030` | [Combat resolution: vanilla FE8 hit / avoid / might](decisions/0030-combat-resolution-vanilla-fe8-hit-avoid-might.md) | 2026-05-28 | — |
| `0031` | [d20: cosmetic crit flourish only](decisions/0031-d20-cosmetic-crit-flourish-only.md) | 2026-05-28 | — |
| `0032` | [The d20 flourish SHIPS (#11): a gold nat-20 pops at the crit flash's teardown.](decisions/0032-the-d20-flourish-ships-a-gold-nat-20-pops.md) | 2026-07-02 | #11 |
| `0033` | [AC (Armor Class): dropped as a mechanic](decisions/0033-ac-dropped-as-a-mechanic.md) | 2026-05-28 | — |
| `0034` | [Saving throws: dropped → vanilla FE magic](decisions/0034-saving-throws-dropped-vanilla-fe-magic.md) | 2026-05-28 | — |
| `0035` | [Advantage / disadvantage: dropped](decisions/0035-advantage-disadvantage-dropped.md) | 2026-05-28 | — |
| `0036` | [Damage: vanilla FE armor-subtraction model (nothing layered under it)](decisions/0036-damage-vanilla-fe-armor-subtraction-model.md) | 2026-05-28 | — |
| `0037` | [Critical hits: vanilla FE (skill-based rate, ×3 damage)](decisions/0037-critical-hits-vanilla-fe.md) | 2026-05-28 | — |
| `0038` | [Doubling: vanilla FE (unchanged)](decisions/0038-doubling-vanilla-fe.md) | May 2026 | — |
| `0039` | [Damage-type resistance/vulnerability/immunity: DROPPED as a mechanic](decisions/0039-damage-type-resistance-vulnerability-immunity-dropped-as-a-mechanic.md) | 2026-05-28 | — |
| `0040` | [Hit-rate tuning: vanilla FE, no special floor needed](decisions/0040-hit-rate-tuning-vanilla-fe-no-special-floor-needed.md) | 2026-05-28 | — |
| `0041` | [Field parity: our chapter N fields what vanilla FE8 chapter N fields — both sides.](decisions/0041-field-parity-our-chapter-n-fields-what-vanilla-fe8.md) | 2026-06-10 | — |
| `0042` | [Party-side parity: donor personal lines + a per-lord survivability floor — never enemy or stat inflation.](decisions/0042-party-side-parity-donor-personal-lines-a-per-lord.md) | 2026-06-18 | — |
| `0043` | [Difficulty is checked in fidelity tiers, and the roster↔map loop is bidirectional — a chapter is not...](decisions/0043-difficulty-is-checked-in-fidelity-tiers-and-the-rostermap.md) | 2026-07-17 | — |
| `0044` | [Match the twin's CLASS MIX, not just its totals — the weapon triangle is invisible to the per-slot averages.](decisions/0044-match-the-twin-s-class-mix-not-just-its.md) | 2026-07-23 | — |
| `0045` | [A boss is class base PLUS a personal stat line — that, not the class, is why FE8 bosses are walls.](decisions/0045-a-boss-is-class-base-plus-a-personal-stat.md) | 2026-07-23 | — |
| `0046` | [Corollary — our undead reskins read GLASSY against the parity yardstick, so match clear-load with high-Spd beasts +...](decisions/0046-corollary-our-undead-reskins-read-glassy-against-the-parity.md) | 2026-07-22 | #25 |
| `0047` | [Refinement (2026-07-23) — the RIGHT fix for the glassy problem is a SKIN divorce, not a composition fight: put undead...](decisions/0047-refinement-the-right-fix-for-the-glassy-problem-is.md) | 2026-07-23 | #25 |
| `0048` | [Each recruit's JOIN uses vanilla FE8 primitives, wired per its own method — do NOT generalize:](decisions/0048-each-recruit-s-join-uses-vanilla-fe8-primitives-wired.md) | 2026-07-08 | #23 |
| `0049` | [ch04 and ch05 each map 1:1 to their numeric FE8 twin (map AND parity); theme is layered, not borrowed.](decisions/0049-ch04-and-ch05-each-map-1-1-to-their.md) | 2026-07-15 | #24 #25 |
| `0050` | [A map change picks its tiles by TERRAIN, and a declared terrain is not a painted tile. ch04's Iron Axe exists because...](decisions/0050-a-map-change-picks-its-tiles-by-terrain-and.md) | 2026-08-02 | #205 #214 |
| `0051` | [The felled snag keeps vanilla's full three-tile silhouette, winterized in snowy-bern (#24).](decisions/0051-the-felled-snag-keeps-vanilla-s-full-three-tile.md) | 2026-08-10 | #24 |
| `0052` | [Ch3 "The Termalaine Mine" — four sanctioned deviations from strict per-chapter parity.](decisions/0052-ch3-the-termalaine-mine-four-sanctioned-deviations-from-strict.md) | 2026-06-26 | — |
| `0053` | [Ch3 layout = vanilla Borgo geometry repainted, NOT a custom Gem-Mine blockout.](decisions/0053-ch3-layout-vanilla-borgo-geometry-repainted-not-a-custom.md) | 2026-07-04 | #23 |
| `0054` | [Ch3 chains off ch02's ending (MNC2(0x4)); the party persists, no armed seed.](decisions/0054-ch3-chains-off-ch02-s-ending-the-party-persists.md) | 2026-07-11 | #23 |
| `0055` | [Ch3 chests + doors ride ONE per-chapter MapChange array; a door opens to the tile below it.](decisions/0055-ch3-chests-doors-ride-one-per-chapter-mapchange-array.md) | 2026-07-11 | #23 |
| `0056` | [A campaign item icon can use a colour pal 0 lacks, via an additive third item palette.](decisions/0056-a-campaign-item-icon-can-use-a-colour-pal.md) | 2026-06-20 | — |
| `0057` | [Lord floor, runtime mechanism (#45 3b/3c): a build-baked table applied once at the first player phase.](decisions/0057-lord-floor-runtime-mechanism-a-build-baked-table-applied.md) | 2026-06-19 | #45 |
| `0058` | [Per-chapter parity beyond Ch1 = enemy-pressure vs a parity_reference vanilla chapter.](decisions/0058-per-chapter-parity-beyond-ch1-enemy-pressure-vs-a.md) | 2026-06-19 | — |
| `0059` | [How the deploy cap + prep screen are actually wired (the [decomp] mechanism).](decisions/0059-how-the-deploy-cap-prep-screen-are-actually-wired.md) | 2026-06-10 | — |
| `0060` | [No world map ⇒ GetBattleMapKind() falls back to STORY (engine hardening).](decisions/0060-no-world-map-getbattlemapkind-falls-back-to-story.md) | 2026-06-10 | — |
| `0061` | [Game over = the lord-analog only; story-required allies "retreat" instead.](decisions/0061-game-over-the-lord-analog-only-story-required-allies.md) | 2026-06-09 | — |
| `0062` | [Player-chosen lord (#42): route-split menu between the Northlook muster and preps.](decisions/0062-player-chosen-lord-route-split-menu-between-the-northlook.md) | 2026-06-10 | #42 |
| `0063` | [Lord-select UI (#46): the existing #42 menu COMPOSED with stock components, not a bespoke screen.](decisions/0063-lord-select-ui-the-existing-42-menu-composed-with.md) | 2026-06-24 | #42 #46 |
| `0064` | [Chapter outcomes ride gDefeatTalkList; entries go at the HEAD of the table.](decisions/0064-chapter-outcomes-ride-gdefeattalklist-entries-go-at-the-head.md) | 2026-06-09 | — |
| `0065` | [Automated playtests: mGBA Lua scripting drives deterministic win/lose checks.](decisions/0065-automated-playtests-mgba-lua-scripting-drives-deterministic-win-lose.md) | 2026-06-09 | — |
| `0066` | [Playtest platform first brick = a generic SMOKE LIVENESS net, not more hand-scripted scenarios (#49).](decisions/0066-playtest-platform-first-brick-a-generic-smoke-liveness-net.md) | 2026-06-19 | #49 |
| `0067` | [Playtest platform brick 2 = a greedy CLEAR-BOT that proves completability with real combat (#60).](decisions/0067-playtest-platform-brick-2-a-greedy-clear-bot-that.md) | 2026-06-19 | #60 |
| `0068` | [Playtest platform brick 3 = a SEEDED random-input fuzzer ("smart monkey") over the same I/O layer (#49).](decisions/0068-playtest-platform-brick-3-a-seeded-random-input-fuzzer.md) | 2026-06-19 | #49 |
| `0069` | [Playtest platform brick 4 = an LLM-player as a SOAK/BALANCE tool, built policy-and-transport-first (#63).](decisions/0069-playtest-platform-brick-4-an-llm-player-as-a.md) | 2026-06-20 | #63 |
| `0070` | [#63 M2 = the sidecar handshake ships PROVIDER-AGNOSTIC — a free local model is one env var away.](decisions/0070-63-m2-the-sidecar-handshake-ships-provider-agnostic-a.md) | 2026-07-02 | #63 |
| `0071` | [Playtest controller contract = observe, classify, enumerate, guard one input, verify, trace (#220).](decisions/0071-playtest-controller-contract-observe-classify-enumerate-guard-one-input.md) | 2026-08-03 | #63 #220 |
| `0072` | [What the contract costs, measured, so it is not re-litigated (Nicolas's standing question).](decisions/0072-what-the-contract-costs-measured-so-it-is-not.md) | 2026-08-06 | #220 #238 |
| `0073` | [Recording a cutscene as a review GIF (the standard way to show Nicolas motion).](decisions/0073-recording-a-cutscene-as-a-review-gif.md) | 2026-06-17 | #21 #219 #220 |
| `0074` | [One manifest owns "what a playtest scenario needs"; run.sh and the matrix runner both read it (#231).](decisions/0074-one-manifest-owns-what-a-playtest-scenario-needs-run.md) | 2026-08-05 | #222 #231 |
| `0075` | [Chapter title cards are IMAGES, recomposed from vanilla glyphs.](decisions/0075-chapter-title-cards-are-images-recomposed-from-vanilla-glyphs.md) | 2026-06-09 | — |
| `0076` | [A spawn-node story chapter needs the no-world-map title fallback, not just a recomposed card.](decisions/0076-a-spawn-node-story-chapter-needs-the-no-world.md) | 2026-07-11 | — |
| `0077` | [Every decomp file an engine hook patches must be registered in PATCHED_DECOMP_FILES.](decisions/0077-every-decomp-file-an-engine-hook-patches-must-be.md) | 2026-07-11 | — |
| `0078` | [Seize-map legibility: the seize tile must read as a seize point and the boss sits on it — a level-design checkpoint](decisions/0078-seize-map-legibility-the-seize-tile-must-read-as.md) | 2026-06-19 | #56 #57 |
| `0079` | [Title banner theme: "glacial blue", a pure PALETTE recolor (no pixel edits).](decisions/0079-title-banner-theme-glacial-blue-a-pure-palette-recolor.md) | 2026-06-09 | — |
| `0295` | [The party-level band is DERIVED from the exp economy](decisions/0295-the-party-level-band-is-derived-from-the-exp-economy.md) | 2026-09-18 | #367 |
| `0310` | [The difficulty report fields the party that arrives, at the level it arrives at](decisions/0310-the-difficulty-report-fields-the-party-that-arrives.md) | 2026-10-01 | #430 #367 |
| `0311` | [The difficulty report reads its absolute metrics over the dice](decisions/0311-the-difficulty-report-reads-its-metrics-over-the-dice.md) | 2026-10-01 | #430 |
| `0312` | [The danger map reads what the cartridge rolls, and is calibrated against the ch06 runs](decisions/0312-the-danger-map-is-calibrated-against-the-ch06-runs.md) | 2026-10-01 | #430 #367 #26 |
| `0313` | [ch06's west hull is 28 HP, because its fuse keeps vanilla Ch6's foot slack](decisions/0313-ch06-s-west-hull-keeps-vanilla-s-foot-slack.md) | 2026-10-02 | #26 #430 |
| `0314` | [fe_combat reads the 2RN hit and the crit](decisions/0314-fe-combat-reads-the-2rn-hit-and-the-crit.md) | 2026-10-02 | #430 |
| `0315` | [The exp guard walks vanilla's route once](decisions/0315-the-exp-guard-walks-vanillas-route-once.md) | 2026-10-02 | #430 |
| `0316` | [Parity measures each force against the party that meets it](decisions/0316-parity-measures-each-force-against-the-party-that-meets-it.md) | 2026-10-02 | #430 |
| `0317` | [The timeline reads when each force reaches the deploy front](decisions/0317-the-timeline-reads-when-each-force-reaches-the-front.md) | 2026-10-02 | #430 |
| `0318` | [A zone-triggered wave arrives on the party's earliest entry into its zone](decisions/0318-a-zone-wave-arrives-on-the-partys-earliest-entry.md) | 2026-10-02 | #430 |
| `0319` | [ch00's guests fight on their twins' lines](decisions/0319-ch00-s-guests-fight-on-their-twins-lines.md) | 2026-10-02 | #430 |
| `0320` | [The founding party is handed the prologue's pay](decisions/0320-the-founding-party-is-handed-the-prologues-pay.md) | 2026-10-02 | #430 #403 |
| `0321` | [trex and lupin join on lines that fit where they join](decisions/0321-trex-and-lupin-join-on-join-appropriate-lines.md) | 2026-10-02 | #403 #430 |
| `0322` | [Hlin carries a Killer Axe, and ch00's guards carry lances](decisions/0322-hlin-carries-a-killer-axe-and-the-guards-carry-lances.md) | 2026-10-02 | #430 |
| `0324` | [The role check reads both forces against our party](decisions/0324-the-role-check-reads-both-forces-against-our-party.md) | 2026-10-03 | #430 |
| `0325` | [Ravisin holds Saar's party-rounds](decisions/0325-ravisin-holds-saars-party-rounds.md) | 2026-10-03 | #430 |
| `0326` | [A chapter may carry an accepted party residual](decisions/0326-a-chapter-may-carry-an-accepted-party-residual.md) | 2026-10-03 | #430 |
| `0329` | [ch06's axe and sword blocks carry tridents](decisions/0329-ch06-s-axe-and-sword-blocks-carry-tridents.md) | 2026-10-05 | #26 |
| `0330` | [The twin is the chapter number, whatever map the chapter borrows](decisions/0330-the-twin-is-the-chapter-number.md) | 2026-10-05 | #459 |
| `0342` | [The roster keeps vanilla's recruit cadence; ch07 and ch08 add Esio Trot, Meriwa and the White Moose](decisions/0342-the-roster-keeps-vanilla-s-recruit-cadence.md) | 2026-10-11 | #459 #27 #25 #28 |
| `0343` | [Dorbulgruf fights as a Fighter, on Gheb's line](decisions/0343-dorbulgruf-fights-as-a-fighter-on-gheb-s-line.md) | 2026-10-11 | #27 |
| `0351` | [The White Moose is a Cavalier on Forde's line, as enemy and as recruit](decisions/0351-the-white-moose-is-a-cavalier-on-forde-s-line.md) | 2026-10-18 | #502 #25 #28 |
| `0353` | [While chapters are unlocked, the verdict diff is the regression signal](decisions/0353-while-chapters-are-unlocked-the-verdict-diff-is-the-signal.md) | 2026-10-19 | #510 |
| `0354` | [The parity model loads units as the ROM loads them](decisions/0354-the-parity-model-loads-units-as-the-rom-loads-them.md) | 2026-10-19 | #490 #510 |
| `0355` | [The parity gate grades all three difficulty modes, never the authored table](decisions/0355-the-gate-grades-all-three-difficulty-modes.md) | 2026-10-19 | #510 |
| `0356` | [An enemy attacks with the weapon the AI picks against that target](decisions/0356-an-enemy-attacks-with-the-weapon-the-ai-picks.md) | 2026-10-19 | #510 |
| `0357` | [The parity read rolls every enemy's stats as the engine loads them, once per career](decisions/0357-enemy-stats-are-rolled-per-career.md) | 2026-10-21 | #510 |
| `0358` | [The parity read fields its team per career, forced units first, in the ROM's unit order](decisions/0358-the-field-is-chosen-per-career.md) | 2026-10-21 | #510 |
| `0359` | [Strategy sections are claims the parity read checks, never an input](decisions/0359-strategy-claims-are-checked-never-an-input.md) | 2026-10-21 | #510 |
| `0360` | [Tomes carry their FE8 weapon type and sit on the magic triangle](decisions/0360-tomes-sit-on-the-magic-triangle.md) | 2026-10-22 | #510 |
| `0361` | [A class's combat tags are read from the decomp, never kept by hand](decisions/0361-class-tags-are-read-from-the-decomp.md) | 2026-10-22 | #510 |
| `0363` | [A chapter not written yet gets no difficulty reading](decisions/0363-a-chapter-not-written-yet-is-its-vanilla-twin.md) | 2026-10-22 | #510 |
| `0364` | [Threat is the heaviest engagement](decisions/0364-threat-is-the-heaviest-engagement.md) | 2026-10-22 | #510 #335 |
| `0365` | [Kits: the happy path is graded, the guaranteed path printed beside it](decisions/0365-kits-the-happy-path-is-graded.md) | 2026-10-22 | #510 |
| `0368` | [The step-9 bot is one pure policy, styled by what it refuses to end its move on](decisions/0368-the-bot-is-one-pure-policy-styled-by-what-it-refuses.md) | 2026-10-26 | #510 |
| `0369` | [The bot reads the game's own danger zone and forecast, by running FE8's functions in a sandbox](decisions/0369-the-bot-reads-the-games-own-danger-zone-and-forecast.md) | 2026-10-26 | #510 |
| `0370` | [The bot plays chapter to chapter through the game's own screens, and shops at the world map's open stock](decisions/0370-the-bot-plays-campaigns-through-the-games-own-screens.md) | 2026-10-27 | #510 |
| `0372` | [Every chapter boss's row carries CA_BOSS, and its personal line holds every level it has](decisions/0372-every-boss-row-carries-ca-boss.md) | 2026-10-28 | #545 |
| `0373` | [Line units take vanilla's levels, so the exp is spread as vanilla spread it](decisions/0373-a-line-takes-vanilla-s-level-on-each-post.md) | 2026-10-28 | #545 #510 |
| `0374` | [A bot result is read beside vanilla's, and the bot is proven on vanilla before ours is judged](decisions/0374-a-bot-result-is-read-beside-vanilla.md) | 2026-10-28 | #510 |
| `0375` | [A style's risk tolerance is not a declared value: the styles are the variation](decisions/0375-a-styles-risk-tolerance-is-not-declared.md) | 2026-10-28 | #510 |
| `0376` | [A clean clear has four parts, a vanilla chapter without one is a bot fault, and the bot clears all of vanilla's Eirika...](decisions/0376-a-clean-clear-has-four-parts-and-vanilla-is-the-bar.md) | 2026-10-29 | #510 |
| `0379` | [A theft spoils a clean clear only when the thief took something it ranks above the stat boosters](decisions/0379-a-theft-spoils-a-clean-clear-only-above-the-boosters.md) | 2026-10-29 | #510 |
| `0380` | [A sandbox call returns into the BIOS's Halt, not a spinning branch-to-self loop](decisions/0380-the-sandbox-call-halts-in-the-bios-instead-of-spinning.md) | 2026-10-30 | #510 |
| `0381` | [A Talk recruit is its nearest talker's march goal, and the planner pays a green unit's death as one of ours](decisions/0381-a-talk-recruit-is-a-march-goal-and-a-green-death-is-paid.md) | 2026-10-30 | #510 |
| `0382` | [The planner pays what the clean clear counts (a recruit's death, a lord's as the chapter), plays our uncertain kills...](decisions/0382-the-planner-pays-what-the-clean-clear-counts-and-the-guide-plays-joshua.md) | 2026-10-30 | #510 |
| `0383` | [The planner weighs what is still left to get: each open goal's worth x the chance of getting it, and the win closes the...](decisions/0383-the-planner-weighs-what-is-still-left-to-get.md) | 2026-10-30 | #510 |
| `0384` | [The planner ranks plans by survival first: a fixed risk cap per style, then what a plan forfeits, then progress; prices...](decisions/0384-the-planner-ranks-survival-first-with-a-fixed-cap-per-style.md) | 2026-11-01 | #510 |
| `0385` | [Step 9's verdict is any player death on attempt 1, compared with exact bounds at 50, 100 and 200 pairs and a ±10-point...](decisions/0385-the-verdict-is-any-player-death-on-attempt-one.md) | 2026-11-01 | #510 |
| `0386` | [A retry remembers only the reinforcement arrival turns a failed attempt showed on screen](decisions/0386-a-retry-remembers-only-the-arrival-turns-it-saw.md) | 2026-11-01 | #510 |
| `0387` | [A run's record says whether its environment held, and a bot fault is not an environment fault](decisions/0387-a-record-says-whether-its-environment-held.md) | 2026-11-01 | #510 |
| `0388` | [An attempt record is graded and cause-attributed; a clean clear is derived and descriptive](decisions/0388-an-attempt-record-is-graded-and-cause-attributed.md) | 2026-11-01 | #510 |
| `0389` | [A second enemy phase is judged only at irreversible transitions, under a fixed budget](decisions/0389-a-second-enemy-phase-is-judged-only-at-irreversible-transitions.md) | 2026-11-03 | #510 |
| `0392` | [A failure label needs a replayed witness; diagnostics never feed production](decisions/0392-a-failure-label-needs-a-replayed-witness.md) | 2026-11-07 | #510 |
| `0395` | [The instrument is frozen on a pinned suite with held-out seeds; promotion rules](decisions/0395-the-instrument-is-frozen-on-a-pinned-suite-with-held-out-seeds.md) | 2026-11-07 | #510 |
| `0396` | [A bot decision is an ordering of the game's outcomes; only the game forbids](decisions/0396-a-bot-decision-is-an-ordering-of-outcomes-only-the-game-forbids.md) | 2026-11-08 | #510 |
| `0397` | [A key an enemy drops is a way to a chest or through a door, and the judged enemy phase plays on the map the plan opens](decisions/0397-a-key-an-enemy-drops-is-a-way-and-the-judged-phase-plays-on-the-opened-map.md) | 2026-11-10 | #510 |
| `0398` | [The bot rescues and drops a green unit, and a recruit's death chance breaks ties after the forfeit](decisions/0398-the-bot-rescues-and-drops-and-a-recruits-death-chance-breaks-ties.md) | 2026-11-10 | #510 |
| `0399` | [A retry learns what earlier attempts showed on screen, and a chapter start gets 12 tries](decisions/0399-a-retry-learns-what-earlier-attempts-showed-and-a-chapter-start-gets-12-tries.md) | 2026-11-10 | #510 |
| `0400` | [First attempts: a death is graded by the plan that moved its unit, the mend goes on with no plan under the cap, and the...](decisions/0400-first-attempts-a-death-is-graded-by-its-mover-the-mend-goes-on-and-fog-breaks-ties.md) | 2026-11-10 | #510 |
| `0401` | [On a Defeat Boss map a boss the party knows of is the march goal, in sight or remembered](decisions/0401-on-a-defeat-boss-map-a-boss-the-party-knows-of-is-the-march-goal.md) | 2026-11-11 | #510 |
| `0402` | [The team pick covers the scarcest demand first](decisions/0402-the-team-pick-covers-the-scarcest-demand-first.md) | 2026-11-11 | #510 |
| `0403` | [A wait that gains nothing ends: a stalled goal does not hold the win, and sixteen quiet player phases end the attempt](decisions/0403-a-wait-that-gains-nothing-ends-a-stalled-goal-does-not-hold-the-win-and-sixteen-quiet-player-phases-end-the-attempt.md) | 2026-11-12 | #510 |
| `0404` | [Retries get different dice: the game's RNG is advanced by the attempt number, never re-seeded](decisions/0404-retries-get-different-dice-the-games-rng-is-advanced-by-the-attempt-number-never-re-seeded.md) | 2026-11-12 | #510 |
| `0405` | [The rank sees each offered goal act, and one plan without the Seize](decisions/0405-the-rank-sees-each-offered-goal-act-and-one-plan-without-the-seize.md) | 2026-11-13 | #510 |
| `0406` | [A probe plays only the runs it names, and the leak guard lists every leak](decisions/0406-a-probe-plays-only-the-runs-it-names-and-the-leak-guard-lists-every-leak.md) | 2026-11-13 | #510 |
| `0407` | [A simulated enemy phase starts as the game's does](decisions/0407-a-simulated-enemy-phase-starts-as-the-games-does.md) | 2026-11-13 | #510 |
| `0408` | [A hurt unit is offered its own heal at any HP below max, and a held unit weighs it](decisions/0408-a-hurt-unit-is-offered-its-own-heal-at-any-hp-below-max-and-a-held-unit-weighs-it.md) | 2026-11-13 | #510 |
| `0409` | [The scout lap carries a campaign past a chapter it cannot clear clean](decisions/0409-the-scout-lap-carries-a-campaign-past-a-chapter-it-cannot-clear-clean.md) | 2026-11-13 | #510 #664 |
| `0410` | [A door opens its whole map change, and a way may run through several doors](decisions/0410-a-door-opens-its-whole-map-change-and-a-way-runs-through-several.md) | 2026-11-14 | #510 |
| `0411` | [A judged enemy phase splits on a counter kill only above a floor, and a decision that runs away ends its attempt timeout](decisions/0411-a-judged-phase-splits-on-a-counter-kill-only-above-a-floor-and-a-runaway-decision-times-out.md) | 2026-11-14 | #510 |
| `0412` | [The shop arms a unit by the game's own can-use and uses left, and the pick reads it holding what the shop will buy](decisions/0412-the-shop-arms-every-fielded-unit-by-the-games-can-use-and-uses-left-and-the-pick-reads-it-holding-the-item.md) | 2026-11-14 | #510 |
| `0413` | [The convoy gives back: weapons before the shop, seals and boosters after it](decisions/0413-the-convoy-gives-back-weapons-before-the-shop-seals-and-boosters-after-it.md) | 2026-11-14 | #510 |
| `0414` | [The plan counts the experience the game would award: its attacks, its counters, its heals](decisions/0414-the-plan-counts-the-experience-the-game-would-award-its-attack.md) | 2026-11-14 | #510 |
| `0415` | [One split floor bounds the whole judged plan: its uncertain kills and its enemy phases](decisions/0415-one-split-floor-bounds-the-whole-judged-plan.md) | 2026-11-15 | #510 |
| `0416` | [What a unit cannot use goes to the convoy, and a spare comes before the last weapon breaks](decisions/0416-what-a-unit-cannot-use-goes-to-the-convoy-and-a-spare-comes-before-the-last-weapon-breaks.md) | 2026-11-15 | #510 |
| `0417` | [Each saved start names the bots that played up to it, and a resume says when it is stale](decisions/0417-each-saved-start-names-the-bots-that-played-up-to-it.md) | 2026-11-15 | #510 |
| `0418` | [The seal and booster checks are asked only of seals and boosters](decisions/0418-the-seal-and-booster-checks-are-asked-only-of-seals-and-boosters.md) | 2026-11-15 | #510 |
| `0419` | [A ballista's rider is planned as the game shows it: no Attack of its own, no other ballista's tile](decisions/0419-a-ballista-rider-is-planned-as-the-game-shows-it-no-attack-of-its-own.md) | 2026-11-15 | #510 |
| `0420` | [A door a teammate opens is every unit's way, and the convoy's key is taken when no one can open it](decisions/0420-a-door-a-teammate-opens-is-every-units-way-and-the-convoys-key-is-taken-when-no-one-can.md) | 2026-11-15 | #510 |
| `0421` | [A struck unit no heal reaches is judged on three enemy phases](decisions/0421-a-struck-unit-no-heal-reaches-is-judged-on-three-enemy-phases.md) | 2026-11-15 | #510 |
| `0422` | [A unit on the tile a teammate's act needs is offered a free tile](decisions/0422-a-unit-on-the-tile-a-teammates-act-needs-is-offered-a-free-tile.md) | 2026-11-15 | #510 |
| `0423` | [A plan pays for the weapon uses it spends, over the cheapest weapon that makes the same strike](decisions/0423-a-plan-pays-for-the-weapon-uses-it-spends-over-the-cheapest-weapon-that-makes-the-same-strike.md) | 2026-11-18 | #642 #510 |
| `0424` | [The simulated enemy phase plays each weapon at the uses it will have](decisions/0424-the-simulated-enemy-phase-plays-each-weapon-at-the-uses-it-will-have.md) | 2026-11-18 | #644 #510 |
| `0425` | [The assault seats only strikers that hurt the boss, and baits when they cannot kill it](decisions/0425-the-assault-seats-only-strikers-that-hurt-the-boss-and-baits-when-they-cannot-kill-it.md) | 2026-11-18 | #641 #510 |
| `0426` | [The vanilla party band runs both routes to the end and reads chapters by constant](decisions/0426-the-vanilla-party-band-runs-both-routes-to-the-end-and-reads-chapters-by-constant.md) | 2026-11-18 | #639 #510 |
| `0427` | [A wall falls to the strikers a plan stands at it, and a strike is worth the turns it takes off a way](decisions/0427-a-wall-falls-to-the-strikers-a-plan-stands-at-it-and-a-strike-is-worth-the-turns-it-takes-off-a-way.md) | 2026-11-18 | #655 #510 |
| `0431` | [A plan that opens a door or kills an enemy gives its later units the acts the change makes new](decisions/0431-a-plan-that-opens-a-door-or-kills-an-enemy-gives-its-later-units-the-acts-the-change-makes-new.md) | 2026-11-19 | #661 #670 #671 #510 |
| `0432` | [The judged enemy phase plays the berserk phase first](decisions/0432-the-judged-enemy-phase-plays-the-berserk-phase-first.md) | 2026-11-19 | #660 #510 |
| `0433` | [The judged enemy phase plays an enemy's status staff](decisions/0433-the-judged-enemy-phase-plays-an-enemys-status-staff.md) | 2026-11-19 | #674 #660 #510 |
| `0434` | [A talk the bot chose answers its question Yes](decisions/0434-a-talk-the-bot-chose-answers-its-question-yes.md) | 2026-11-20 | #679 #640 #510 |
| `0435` | [A sandbox that refreshes the maps puts the unit map back](decisions/0435-a-sandbox-that-refreshes-the-maps-puts-the-unit-map-back.md) | 2026-11-20 | #681 #640 #510 |
| `0436` | [An owed recruit a retry saw arrive is a goal before it arrives](decisions/0436-an-owed-recruit-a-retry-saw-arrive-is-a-goal-before-it-arrives.md) | 2026-11-20 | #510 #683 |
| `0439` | [Holding still is not a plan once the bot stalls](decisions/0439-holding-still-is-not-a-plan-once-the-bot-stalls.md) | 2026-11-21 | #699 #510 |
| `0440` | [A recruit on a locked tile is talked to beside it](decisions/0440-a-recruit-on-a-locked-tile-is-talked-to-beside-it.md) | 2026-11-21 | #710 #699 #510 |
| `0441` | [A wound the tile heals back is not progress](decisions/0441-a-wound-the-tile-heals-back-is-not-progress.md) | 2026-11-21 | #709 #699 #510 |
| `0442` | [A Chest Key opens one chest, and a thief's steal is priced from the simulated enemy phase](decisions/0442-a-chest-key-opens-one-chest-and-a-thief-is-priced-from-the-simulated-phase.md) | 2026-11-21 | #711 #699 #510 |
| `0443` | [A chest goes to a unit that opens it itself, and a stalled sent pair is paired fresh](decisions/0443-a-chest-goes-to-a-unit-that-opens-it-and-a-stalled-pair-is-paired-fresh.md) | 2026-11-21 | #719 #510 |
| `0444` | [A march also offers the nearest tile where a death is impossible](decisions/0444-a-march-also-offers-the-nearest-tile-where-a-death-is-impossible.md) | 2026-11-22 | #714 #699 #510 |
| `0445` | [A DefeatBoss boss is the win on any map](decisions/0445-a-defeatboss-boss-is-the-win-on-any-map.md) | 2026-11-22 | #721 #699 #510 |
| `0446` | [A recruit's arrival and scripted removal are read from the turn events](decisions/0446-a-recruits-arrival-and-scripted-removal-are-read-from-the-turn-events.md) | 2026-11-22 | #724 #699 #510 |
| `0447` | [A recruit on the field is met where his AI takes him](decisions/0447-a-recruit-on-the-field-is-met-where-his-ai-takes-him.md) | 2026-11-22 | #724 #699 #510 |
| `0448` | [The judged enemy phase plays an AREA event's AI changes](decisions/0448-the-judged-enemy-phase-plays-an-area-events-ai-changes.md) | 2026-11-22 | #712 #699 #510 |
| `0449` | [A retry remembers an arrival by its class and turn, not its slot](decisions/0449-a-retry-remembers-an-arrival-by-its-class-and-turn-not-its-slot.md) | 2026-11-22 | #713 #510 |
| `0450` | [A goal driven to none before its deadline is forfeit](decisions/0450-a-goal-driven-to-none-before-its-deadline-is-forfeit.md) | 2026-11-22 | #714 #699 #510 |
| `0451` | [A wait holding the weapon whose counter spares a recruit](decisions/0451-a-wait-holding-the-weapon-that-spares-a-recruit.md) | 2026-11-22 | #730 #699 #510 |
| `0452` | [An owed recruit no one may Talk yet is a recruit to spare](decisions/0452-an-owed-recruit-no-one-may-talk-yet-is-a-recruit-to-spare.md) | 2026-11-22 | #730 #699 #510 |
| `0453` | [An attack holding the weapon whose counter spares a recruit](decisions/0453-an-attack-holding-the-weapon-that-spares-a-recruit.md) | 2026-11-22 | #730 #699 #510 |
| `0454` | [An enemy-phase death is graded by the committed plan's weighted read](decisions/0454-an-enemy-phase-death-is-graded-by-the-committed-plans-weighted-read.md) | 2026-11-22 | #717 #510 |
| `0455` | [A fogged enemy plays from the tile it was last seen on](decisions/0455-a-fogged-enemy-plays-from-the-tile-it-was-last-seen-on.md) | 2026-11-22 | #713 #699 #510 |
| `0456` | [The fog read sums the strikes of the arrivals no one has seen](decisions/0456-the-fog-read-sums-the-strikes-of-the-unseen-arrivals.md) | 2026-11-22 | #713 #699 #510 |
| `0458` | [An advance is material, and an under-cap march is not idle](decisions/0458-an-advance-is-material-and-an-under-cap-march-is-not-idle.md) | 2026-11-23 | #744 #699 #510 |
| `0459` | [A sandbox strike equips its weapon](decisions/0459-a-sandbox-strike-equips-its-weapon.md) | 2026-11-23 | #743 #510 |
| `0460` | [A blow that may kill our unit splits the judged phase, and no unit stays on the map at 0 HP](decisions/0460-a-blow-that-may-kill-splits-the-judged-phase.md) | 2026-11-23 | #743 #510 |
| `0461` | [An enemy that moves without striking moves in the judged phase](decisions/0461-an-enemy-that-moves-without-striking-moves-in-the-judged-phase.md) | 2026-11-23 | #743 #510 |
| `0462` | [A dying carrier sets down whom it carries, in the copy's enemy phase](decisions/0462-a-dying-carrier-sets-down-whom-it-carries.md) | 2026-11-23 | #739 #743 #510 |
| `0463` | [A struck unit keeps its likeliest HP in the copy's enemy phase, never the mean](decisions/0463-a-struck-unit-keeps-its-likeliest-hp-in-the-copy.md) | 2026-11-23 | #743 #510 |
| `0464` | [A retry remembers what it lost and what our acts loaded; attempt 1 plays with no guide](decisions/0464-a-retry-remembers-what-it-lost-and-attempt-1-plays-with-no-guide.md) | 2026-11-23 | #741 #510 |
| `0465` | [A unit's march distance reads its own movement costs](decisions/0465-a-units-march-reads-its-own-movement-costs.md) | 2026-11-24 | #730 #510 |
| `0466` | [A talker marches on a recruit our act will load](decisions/0466-a-talker-marches-on-a-recruit-our-act-will-load.md) | 2026-11-24 | #741 #510 |
| `0467` | [A retry remembers the failed attempt's visible timeline](decisions/0467-a-retry-remembers-the-attempts-visible-timeline.md) | 2026-11-24 | #765 #764 #510 |
| `0468` | [A paid Talk is priced from its script; a talker past the purse is no talker](decisions/0468-a-paid-talk-is-priced-from-its-script.md) | 2026-11-24 | #766 #764 #510 |
| `0469` | [An act on an ally's tile brings the ally's move off it](decisions/0469-an-act-on-an-allys-tile-brings-the-allys-move-off-it.md) | 2026-11-24 | #766 #764 #754 #510 |
| `0470` | [The death cap reads the next enemy phase and the wear, never the lookahead's second phase](decisions/0470-the-cap-reads-the-next-enemy-phase-not-the-lookahead.md) | 2026-11-24 | #766 #743 #510 |
| `0471` | [A talker is staged where it meets the recruit, on the route an earlier attempt saw him walk](decisions/0471-a-talker-is-staged-where-it-meets-the-recruit.md) | 2026-11-24 | #766 #764 #510 |
| `0473` | [A Talk job is worth its best meeting, and the forecast plays a Rogue's locks](decisions/0473-a-talk-job-is-worth-its-best-meeting-and-the-forecast-plays-a-rogues-locks.md) | 2026-11-25 | #766 #775 #764 #510 |
| `0474` | [The verdict compares tries to the first clean clear, pair by pair, within the cap (amends ADR 0385)](decisions/0474-the-verdict-is-tries-to-a-clean-clear.md) | 2026-11-25 | #742 #640 #510 |
| `0475` | [The planner forfeits what the record's clean clear loses: a spoiling theft, and an owed recruit's death whatever its row](decisions/0475-the-planner-forfeits-what-the-records-clean-clear-loses.md) | 2026-11-26 | #730 #711 #764 #510 |
| `0476` | [An under-cap march is idle unless it sets a new low](decisions/0476-an-under-cap-march-is-idle-unless-it-sets-a-new-low.md) | 2026-11-26 | #698 #764 #510 |
| `0477` | [A door that unroofs a room brings its units out in the forecast](decisions/0477-a-door-that-unroofs-a-room-brings-its-units-out-in-the-forecast.md) | 2026-11-26 | #766 #764 #767 #510 |
| `0478` | [A door memory says brings reds waits for its strikers](decisions/0478-a-door-memory-says-brings-reds-waits-for-its-strikers.md) | 2026-11-26 | #766 #764 #767 #510 |
| `0479` | [A teammate's key is a way, by Trade](decisions/0479-a-teammates-key-is-a-way-by-trade.md) | 2026-11-26 | #688 #764 #711 #768 #510 |
| `0480` | [A job's way through a door is priced leg by leg](decisions/0480-a-jobs-way-through-a-door-is-priced-leg-by-leg.md) | 2026-11-26 | #688 #711 #764 #766 #510 |
| `0481` | [A door that took a recruit waits for his talker](decisions/0481-a-door-that-took-a-recruit-waits-for-his-talker.md) | 2026-11-27 | #766 #764 #768 #510 |
| `0482` | [A green's death spoils a clean clear only when the chapter's ending tests that green](decisions/0482-a-greens-death-spoils-a-clean-clear-only-when-the-ending-tests-it.md) | 2026-11-27 | #788 #764 #510 |
| `0483` | [A thief is answered: the holder is kept back or hands the item off, the looter's death keeps its chest, and strikers...](decisions/0483-a-thief-is-answered.md) | 2026-11-27 | #764 #711 #688 #510 |
| `0485` | [A hand-off moves a key only to a unit it opens for, and its giver opens no chest after it](decisions/0485-a-hand-off-moves-a-key-only-to-a-unit-it-opens-for.md) | 2026-11-27 | #764 #688 #510 |
| `0486` | [A Lockpick thief's chest is read closed: the forecast reads the AI's use-item act](decisions/0486-a-lockpick-thief-s-chest-is-read-closed.md) | 2026-11-27 | #764 #510 |
| `0487` | [The mend tries a struck unit's own act holding the weapon that spares a recruit](decisions/0487-the-mend-holds-the-sparing-weapon-on-the-plans-own-act.md) | 2026-11-28 | #730 #764 #510 |
| `0488` | [A Talk waits for strikers at its recruit](decisions/0488-a-talk-waits-for-strikers-at-its-recruit.md) | 2026-11-27 | #764 #730 #510 |
| `0489` | [A unit that arrives mid-map is in the game-over set](decisions/0489-a-unit-that-arrives-mid-map-is-in-the-game-over-set.md) | 2026-11-28 | #764 #510 |
| `0490` | [Every self-heal a unit holds is offered, and the planner picks](decisions/0490-every-self-heal-a-unit-holds-is-offered.md) | 2026-11-28 | #764 #754 #510 |
| `0491` | [A heal's thrown-away HP is counted up to the unit's max HP](decisions/0491-a-heals-waste-is-counted-up-to-max-hp.md) | 2026-11-28 | #764 #754 #510 |
| `0492` | [A plan without the win is offered for any win act, not only the Seize](decisions/0492-a-plan-without-the-win-for-any-win-act.md) | 2026-11-28 | #764 #754 #510 |
| `0493` | [A plan out of a recruit's reach is offered when our blows may fell her](decisions/0493-a-plan-out-of-a-recruits-reach.md) | 2026-11-28 | #764 #730 #510 |
| `0494` | [A door that takes a recruit opens with his talker on her spot](decisions/0494-a-door-that-takes-a-recruit-opens-with-his-talker-on-her-spot.md) | 2026-11-28 | #764 #766 #510 |
| `0495` | [The wear reads a unit whose heal falls short of the blow](decisions/0495-the-wear-reads-a-unit-whose-heal-falls-short-of-the-blow.md) | 2026-11-28 | #743 #764 #510 |
| `0496` | [A worn unit steps out of reach in the army's reply](decisions/0496-a-worn-unit-steps-out-of-reach-in-the-army-s-reply.md) | 2026-11-29 | #743 #764 #510 |
| `0497` | [A red that holds a one-tile way bars the walk and gets a striker](decisions/0497-a-red-that-holds-a-one-tile-way-bars-the-walk-and-gets-a-striker.md) | 2026-11-29 | #767 #764 #510 |
| `0498` | [A looter's kill wins back its chest, and the looter gets a striker](decisions/0498-a-looters-kill-wins-back-its-chest.md) | 2026-11-29 | #767 #711 #764 #510 |
| `0499` | [A release's front is read on the walk no holder bars, and a talker's spot is held for it](decisions/0499-a-releases-strikers-are-read-on-the-walk-no-holder-bars.md) | 2026-11-29 | #766 #767 #764 #510 |
| `0500` | [A looter's theft buries its chest's item](decisions/0500-a-looters-theft-buries-its-chest.md) | 2026-12-01 | #767 #764 #510 |
| `0501` | [On a Rout, every boss is assaulted](decisions/0501-on-a-rout-every-boss-is-assaulted.md) | 2026-12-02 | #764 #510 |
| `0502` | [A strike's counter is read at the HP the plan's earlier blows leave](decisions/0502-a-counter-is-read-at-the-hp-the-plan-leaves.md) | 2026-12-02 | #764 #510 |
| `0503` | [An over-cap assault is judged again without its deadliest striker](decisions/0503-an-over-cap-assault-is-judged-again-without-its-deadliest-striker.md) | 2026-12-02 | #764 #510 |
| `0504` | [A chest a known looter closes stays in the ledger while the looter can be killed](decisions/0504-a-looter-closed-chest-stays-in-the-ledger.md) | 2026-12-02 | #764 #510 |
| `0505` | [A hold prefers a tile no enemy reaches](decisions/0505-a-hold-prefers-a-tile-no-enemy-reaches.md) | 2026-12-03 | #764 #510 |
| `0506` | [A Drop pays for the unit it sets down](decisions/0506-a-drop-pays-for-the-unit-it-sets-down.md) | 2026-12-04 | #764 #510 |
| `0507` | [An enemy in sight plays wherever the plan leaves the fog](decisions/0507-an-enemy-in-sight-plays-wherever-the-plan-leaves-the-fog.md) | 2026-12-04 | #764 #739 #510 |
| `0508` | [Credits on the act-by-act search did not move Ch19](decisions/0508-credits-on-the-act-by-act-search-did-not-move-ch19.md) | 2026-12-05 | #764 #510 |
| `0509` | [A cut enemy phase is the real game with other dice](decisions/0509-a-cut-enemy-phase-is-the-real-game-with-other-dice.md) | 2026-12-05 | #764 #510 |
| `0510` | [The ending's green count gate is a reward of the clean clear](decisions/0510-the-endings-green-count-gate-is-a-reward-of-the-clean-clear.md) | 2026-12-07 | #764 #788 #510 |
| `0511` | [A stored key is read for the units only it opens for](decisions/0511-a-stored-key-is-read-for-the-units-only-it-opens-for.md) | 2026-12-07 | #711 #767 #764 #510 |
| `0512` | [The playout judge picks by default](decisions/0512-the-playout-judge-picks-by-default.md) | 2026-12-08 | #764 #510 |
| `0513` | [The shop reserves chest keys for the most chests seen, and sells money for them](decisions/0513-the-shop-reserves-chest-keys-and-sells-money.md) | 2026-12-10 | #711 #764 #510 |
| `0514` | [A skirmish charges a strong unit's kill the experience the trainees forgo, trains two behind a strong wall, and the...](decisions/0514-a-skirmish-charges-a-strong-kill-the-trainees-forgone-experience.md) | 2026-12-11 | #764 #510 |
| `0515` | [Admission reads the next enemy phase alone; the wear only ranks (amended by ADR 0517: stage 2 of two)](decisions/0515-admission-reads-the-next-enemy-phase-alone-the-wear-only-ranks.md) | 2026-12-11 | #764 #510 |
| `0516` | [A refused story walk fights the band in the way with the whole team, and a band's map can carry the chapter just played](decisions/0516-a-refused-story-walk-fights-the-band-in-the-way-with-the-whole-team.md) | 2026-12-12 | #764 #510 |
| `0517` | [Admission has two stages: the wear read first, the next phase alone where no plan passes](decisions/0517-admission-has-two-stages-the-wear-read-first-the-next-phase-alone-where-none-passes.md) | 2026-12-12 | #764 #510 |
| `0518` | [A run is named by the bot version: the count of main commits that changed the bot](decisions/0518-a-run-is-named-by-the-bot-version-the-count-of-main-commits-that-changed-the-bot.md) | 2026-12-12 | #764 |
| `0519` | [A tile its known closer takes is kept by a take that leads the closer, and the closer is a release](decisions/0519-a-tile-its-known-closer-takes-is-kept-by-a-take-that-leads-the-closer.md) | 2026-12-12 | #764 #510 |
| `0520` | [A closer forces the lead only over the cap, a release keeps other dated takers, and forfeits rank within a cap over it](decisions/0520-a-closer-forces-the-lead-only-over-the-cap-a-release-keeps-other-dated-takers-and-forfeits-rank-within-a-cap-over-it.md) | 2026-12-12 | #764 #510 |
| `0521` | [A dated village, chest or recruit reads in time only through the takers the jobs would play](decisions/0521-a-dated-village-chest-or-recruit-reads-in-time-only-through-the-takers-the-jobs-would-play.md) | 2026-12-13 | #764 |
| `0522` | [The traps due at the end of the turn are a last blow on the unit left on them](decisions/0522-the-traps-due-at-the-end-of-the-turn-are-a-last-blow-on-the-unit-left-on-them.md) | 2026-12-13 | #764 #510 |
| `0523` | [A job's way is read at the enemy phase each stop is stood on](decisions/0523-a-jobs-way-is-read-at-the-enemy-phase-each-stop-is-stood-on.md) | 2026-12-13 | #764 #766 #510 |
| `0524` | [An unarmed unit takes a spare from another unit's bag, and the pick reads it armed](decisions/0524-an-unarmed-unit-takes-a-spare-from-another-units-bag-and-the-pick-reads-it-armed.md) | 2026-12-13 | #764 |
| `0525` | [The judged phases stand a chapter's scripted arrivals in, and a due wave triggers the lookahead](decisions/0525-the-judged-phases-stand-a-chapters-scripted-arrivals-in-and-a-due-wave-triggers-the-lookahead.md) | 2026-12-13 | #764 #510 |
| `0526` | [The judged phase plays a harder blow that switches a later enemy to a kill](decisions/0526-the-judged-phase-plays-a-harder-blow-that-switches-a-later-enemy-to-a-kill.md) | 2026-12-13 | #764 |
| `0527` | [A skirmish is fought with cheap weapons: the costly ones go to the convoy and come back for the story](decisions/0527-a-skirmish-is-fought-with-cheap-weapons.md) | 2026-12-13 | #764 #510 |
| `0529` | [The fog read prices the unseen reds the chapter placed or brought on, inside each unit's death](decisions/0529-the-fog-read-prices-the-unseen-reds-the-chapter-placed-or-brought-on-inside-each-units-death.md) | 2026-12-13 | #764 #510 |
| `0530` | [The playout judge's finalists pass over a wait-tile copy, and a fallback keeps the least-deaths plan](decisions/0530-the-playout-judges-finalists-pass-over-a-wait-tile-copy-and-a-fallback-keeps-the-least-deaths-plan.md) | 2026-12-13 | #764 #510 |
| `0532` | [A harder blow is probed when the enemies after it could together take the unit's HP](decisions/0532-a-harder-blow-is-probed-when-the-enemies-after-it-could-together-take-the-units-hp.md) | 2026-12-14 | #764 #752 |
| `0533` | [A recruit's own slot is no departure, and a recruit our strike fells is a loss on every die it falls under](decisions/0533-a-recruits-own-slot-is-no-departure-and-a-recruit-our-strike-fells-is-a-loss-on-every-die-it-falls-under.md) | 2026-12-14 | #764 #730 |
| `0534` | [The story prep stocks the convoy with cheap weapons for the next skirmish, and the skirmish's fighter takes them](decisions/0534-the-story-prep-stocks-the-convoy-with-cheap-weapons-for-the-next-skirmish.md) | 2026-12-14 | #764 #693 #510 |
| `0535` | [A failed attempt keeps its own jobs, its setup, and why each lost goal was lost](decisions/0535-a-failed-attempt-keeps-its-own-jobs-setup-and-why-each-lost-goal-was-lost.md) | 2026-12-14 | #849 #764 #510 |
| `0536` | [A retry sends help with a goal an earlier attempt's holder lost on the way](decisions/0536-a-retry-sends-help-with-a-goal-its-holder-lost-on-the-way.md) | 2026-12-14 | #849 #764 #510 |
| `0537` | [A retry starts each lost goal's holder nearest it, through the prep screen's Formation](decisions/0537-a-retry-starts-each-lost-goals-holder-nearest-it-through-formation.md) | 2026-12-14 | #849 #764 #510 |
| `0538` | [A healer's stock is the staves it heals with](decisions/0538-a-healers-stock-is-the-staves-it-heals-with.md) | 2026-12-15 | #754 #640 #510 |
| `0539` | [The team may seat a second healer: one that heals from afar, or on a retry after a staff ran dry](decisions/0539-the-team-may-seat-a-second-healer.md) | 2026-12-15 | #754 #640 #510 |
| `0540` | [A healer heads for the wounded, a wounded unit for a healer](decisions/0540-a-healer-heads-for-the-wounded-a-wounded-unit-for-a-healer.md) | 2026-12-15 | #754 #510 |
| `0541` | [A recruit is worth the owed units it unlocks, and a win ends an open chain](decisions/0541-a-recruit-is-worth-the-owed-units-it-unlocks.md) | 2026-12-16 | #849 #510 |
| `0542` | [A unit a remembered act loads stands in its plan's judged phase](decisions/0542-a-unit-a-remembered-act-loads-stands-in-its-plans-judged-phase.md) | 2026-12-16 | #849 #510 |
| `0543` | [A plan is not dropped for what its own door brings out](decisions/0543-a-plan-is-not-dropped-for-what-its-own-door-brings-out.md) | 2026-12-17 | #849 #753 #510 |
| `0544` | [A berserked ally is a threat to the menus, and a cast the phase lands is read one phase ahead](decisions/0544-a-berserked-ally-is-a-threat-and-a-landed-cast-is-read-ahead.md) | 2026-12-17 | #849 #510 |
| `0545` | [The beam keeps the plan that opens a goal, and a Talk on a remembered recruit takes his row](decisions/0545-the-beam-keeps-the-plan-that-opens-a-goal.md) | 2026-12-17 | #849 #510 |

---

## Weapon & Magic Systems

| | decision | date | issues |
|---|---|---|---|
| `0080` | [Weapon triangle: vanilla FE (Sword > Axe > Lance); damage-type names are flavor](decisions/0080-weapon-triangle-vanilla-fe-damage-type-names-are-flavor.md) | 2026-05-29 | — |
| `0081` | [Magic triangle: vanilla FE (Anima > Light > Dark)](decisions/0081-magic-triangle-vanilla-fe.md) | 2026-05-29 | — |
| `0082` | [Damage-type / elemental flavor: dropped as a game feature; deferred to battle-anim art](decisions/0082-damage-type-elemental-flavor-dropped-as-a-game-feature.md) | 2026-06-04 | — |
| `0083` | [Spell economy: finite-use tomes that deplete and are restocked with gold (decision B)](decisions/0083-spell-economy-finite-use-tomes-that-deplete-and-are.md) | 2026-05-29 | — |
| `0084` | [Decision B needs (almost) no code — vanilla FE8 IS the spell economy (#9 delta audit).](decisions/0084-decision-b-needs-no-code-vanilla-fe8-is-the.md) | 2026-07-02 | #9 |
| `0085` | [Iconic matchups are OUT — the vanilla principle covers item DATA, not just mechanisms (#8 reverted).](decisions/0085-iconic-matchups-are-out-the-vanilla-principle-covers-item.md) | 2026-07-02 | #8 |
| `0086` | [Comments are testimony, code is evidence — the comment-drift guard (post-mortem of the "zeroed growths" incident).](decisions/0086-comments-are-testimony-code-is-evidence-the-comment-drift.md) | 2026-07-02 | — |
| `0087` | [~~The difficulty curve projects planned chapters forward from their vanilla reference (#123).~~ — SUPERSEDED...](decisions/0087-the-difficulty-curve-projects-planned-chapters-forward-from-their.md) | 2026-07-02 | #123 |
| `0088` | [MVP weapons = stock FE weapons (no custom Might); personal weapons are post-MVP](decisions/0088-mvp-weapons-stock-fe-weapons-personal-weapons-are-post.md) | 2026-05-30 | — |

---

## Economy

| | decision | date | issues |
|---|---|---|---|
| `0089` | [Gold Pieces (GP) replace FE gold (same mechanic, D&D label)](decisions/0089-gold-pieces-replace-fe-gold.md) | May 2026 | — |
| `0090` | [~~No arena~~ — SUPERSEDED 2026-07-29. The arena is KEPT, and it keeps its name.](decisions/0090-no-arena-superseded-2026-07-29-the-arena-is.md) | 2026-07-29 | — |
| `0091` | [Arena presentation: winter is campaign-wide; attendants remain chapter-owned.](decisions/0091-arena-presentation-winter-is-campaign-wide-attendants-remain-chapter.md) | 2026-08-11 | #265 |
| `0092` | [Gold availability follows vanilla FE8 — no per-chapter clear bonus](decisions/0092-gold-availability-follows-vanilla-fe8-no-per-chapter-clear.md) | 2026-06-17 | — |
| `0345` | [A chapter's in-map shops are its map donor's](decisions/0345-a-chapter-s-shops-are-its-map-donor-s.md) | 2026-10-14 | #493 |
| `0350` | [Scene gold is paid in a scene, with vanilla's own lines](decisions/0350-scene-gold-is-paid-in-the-scene-vanilla-pays-it.md) | 2026-10-16 | #495 |
| `0484` | [The shop buys the keys a chapter's locks still want, after the arms](decisions/0484-the-shop-buys-the-keys-the-locks-still-want.md) | 2026-11-27 | #711 #764 #693 #510 |

---

## Distribution & Scope

| | decision | date | issues |
|---|---|---|---|
| `0093` | [A verdict scenario needs no pixels, so it runs HEADLESS](decisions/0093-a-verdict-scenario-needs-no-pixels-so-it-runs.md) | 2026-08-22 | #302 #308 |
| `0094` | [Headless flipped the parallel-dispatch default — 3.2x](decisions/0094-headless-flipped-the-parallel-dispatch-default-3-2x.md) | 2026-08-23 | #302 #310 |
| `0095` | [The gate is the spine plus the last two chapters; depth lives in the chapter suite](decisions/0095-the-gate-is-the-spine-plus-the-last-two.md) | 2026-08-23 | #302 |
| `0096` | [A blanket pkill is a serial-world habit, and parallel dispatch turned it into a saboteur](decisions/0096-a-blanket-pkill-is-a-serial-world-habit-and.md) | 2026-08-23 | #310 |
| `0097` | [A build is 50 seconds, and 26 of them were the same battle anims every time](decisions/0097-a-build-is-50-seconds-and-26-of-them.md) | 2026-08-23 | #302 #309 |
| `0098` | [A raw pid whose row the build rewrites must be exclusive; an untouched one need not be](decisions/0098-a-raw-pid-whose-row-the-build-rewrites-must-be-exclusive.md) | 2026-09-04 | #26 #364 #490 |
| `0099` | [The parity model prices the YAML; only the EMITTED ROWS are the ROM](decisions/0099-the-parity-model-prices-the-yaml-only-the-emitted.md) | 2026-09-04 | #26 #364 |
| `0100` | [A load-test that reads the roster before PREP settles is a diagnostic that LIES](decisions/0100-a-load-test-that-reads-the-roster-before-prep.md) | 2026-09-04 | #26 |
| `0101` | [The asset table is addressed by a u8, so ch06 RECLAIMS a slot rather than appending](decisions/0101-the-asset-table-is-addressed-by-a-u8-so.md) | 2026-09-03 | #26 |
| `0102` | [Hosting ch06 on a FOGGED slot is what found the fifth inheritable field](decisions/0102-a-hosted-chapter-inherits-its-host-slot-s-fog.md) | 2026-09-03 | #26 |
| `0103` | [A chapter declares its traps; .traps is the fourth inherited field](decisions/0103-a-chapter-declares-its-traps-traps-is-the-fourth.md) | 2026-08-22 | #302 |
| `0104` | [The arena tutorial is safety text, so it plays in every mode](decisions/0104-the-arena-tutorial-is-safety-text-so-it-plays.md) | 2026-08-22 | #303 |
| `0105` | [Ravisin was holding a bar that had moved](decisions/0105-ravisin-was-holding-a-bar-that-had-moved.md) | 2026-08-22 | #303 |
| `0106` | [The parity model must honour baseLevel, or it grades bosses the ROM never touches](decisions/0106-the-parity-model-must-honour-baselevel-or-it-grades.md) | 2026-08-22 | #303 |
| `0107` | [A raw-pid boss must declare baseLevel, or difficulty wipes its stat line](decisions/0107-a-raw-pid-boss-must-declare-baselevel-or-difficulty.md) | 2026-08-22 | #303 |
| `0108` | [Measured in-engine, before the fix (ch05, three runs):](decisions/0108-measured-in-engine-before-the-fix.md) | 2026-08-22 | #303 |
| `0109` | [Vanilla ships three difficulty modes, so we ship three](decisions/0109-vanilla-ships-three-difficulty-modes-so-we-ship-three.md) | 2026-08-22 | #303 |
| `0110` | [What the ruling makes wrong, and therefore what it commits us to:](decisions/0110-what-the-ruling-makes-wrong-and-therefore-what-it.md) | 2026-08-22 | #302 #303 |
| `0111` | [Distribution: private, pre-patched .gba shared with the 7 players (no public ROM or patch)](decisions/0111-distribution-private-pre-patched-gba-shared-with-the-7.md) | 2026-06-20 | #59 |
| `0112` | [Permadeath: player choice via FE8's Casual/Classic toggle](decisions/0112-permadeath-player-choice-via-fe8-s-casual-classic-toggle.md) | May 2026 | — |
| `0113` | [MVP scope: 8 chapters (Prologue–Ch 8), ending at the Eastway scripted defeat → Revel's End cliffhanger](decisions/0113-mvp-scope-8-chapters-ending-at-the-eastway-scripted.md) | 2026-05-31 | — |
| `0114` | [Unbuilt chapter boundaries land on a reusable dev placeholder, not a vanilla map](decisions/0114-unbuilt-chapter-boundaries-land-on-a-reusable-dev-placeholder.md) | 2026-06-17 | — |
| `0115` | [Release versioning: v0.<chapters-playable>.<patch>, staying 0.x until the full MVP ships as v1.0](decisions/0115-release-versioning-v0-chapters-playable-patch-staying-0-x.md) | 2026-06-19 | — |
| `0116` | [Playtest carryover: testers carry their own .sav across builds; a per-release starter save is the fallback](decisions/0116-playtest-carryover-testers-carry-their-own-sav-across-builds.md) | 2026-06-20 | #59 |
| `0352` | [A chapter names its generics, on a pid of its own](decisions/0352-a-chapter-names-its-generics-on-a-pid-of-its-own.md) | 2026-10-18 | #493 |

---

## Art & Audio

| | decision | date | issues |
|---|---|---|---|
| `0117` | [Battle-anim ground platforms: vendored snow/ice (FE-Repo, not stone)](decisions/0117-battle-anim-ground-platforms-vendored-snow-ice.md) | 2026-06-23 | — |
| `0118` | [Faked battle anims: per-CHARACTER (_u25), not per-class clones (#65 M-A → M-B)](decisions/0118-faked-battle-anims-per-character-not-per-class-clones.md) | 2026-06-26 | #65 |
| `0119` | [Faked anim fidelity pass: archer-palette cyan, melee lunge, record-capture (#65 M-B)](decisions/0119-faked-anim-fidelity-pass-archer-palette-cyan-melee-lunge.md) | 2026-06-26 | #65 |
| `0120` | [Faked battle-animation review loop: donor visuals, game-valid previews, and archive cost (#65)](decisions/0120-faked-battle-animation-review-loop-donor-visuals-game-valid.md) | 2026-07-14 | #65 #163 |
| `0121` | [Imported enemy battle anims: transcribe a REAL community animation, bind per-CLASS (#90)](decisions/0121-imported-enemy-battle-anims-transcribe-a-real-community-animation.md) | 2026-07-17 | #90 |
| `0122` | [Process cost worth remembering (see decisions Operational Gotchas + [[feedback_check_precedent_before_inventing]]):](decisions/0122-process-cost-worth-remembering.md) | 2026-07-18 | #190 |
| `0123` | [Three pipeline rules the same unit earned:](decisions/0123-three-pipeline-rules-the-same-unit-earned.md) | 2026-08-03 | #206 |
| `0124` | [Two process rules the same session earned, because both cost a rebuild:](decisions/0124-two-process-rules-the-same-session-earned-because-both.md) | 2026-08-02 | #206 |
| `0125` | [Every ATTACKING banim mode must ARM the HP depletion — the unit it starves is the OPPONENT (#24)](decisions/0125-every-attacking-banim-mode-must-arm-the-hp-depletion.md) | 2026-07-31 | #24 |
| `0126` | [Character-scoped spell colours are campaign data; the tint rides a dedicated overlay global (#165, #168)](decisions/0126-character-scoped-spell-colours-are-campaign-data-the-tint.md) | 2026-07-15 | #165 #168 |
| `0127` | [A caster clones from its OWN class; the spell tint is the flavour lever, not the donor (Rootis, #65)](decisions/0127-a-caster-clones-from-its-own-class-the-spell.md) | 2026-07-17 | #65 |
| `0128` | [Per-caster charge flash: pulse the actor's OWN palette, armed from an EXISTING banim command (#183)](decisions/0128-per-caster-charge-flash-pulse-the-actor-s-own.md) | 2026-07-18 | #183 |
| `0129` | [A HEALER (staff caster) rides ONE anim for heal + defense + post-promo attack — the last PC anim (Sclorbo, #191)](decisions/0129-a-healer-rides-one-anim-for-heal-defense-post.md) | 2026-07-19 | #191 |
| `0130` | [Event backgrounds (BACG): vendored winter CGs, injected as NEW gConvoBackgroundData slots](decisions/0130-event-backgrounds-vendored-winter-cgs-injected-as-new-gconvobackgrounddata.md) | 2026-06-25 | — |
| `0131` | [A dithered CG needs the banks FITTED to it, not tiles that already agree (bg_to_fe8.py)](decisions/0131-a-dithered-cg-needs-the-banks-fitted-to-it.md) | 2026-08-09 | — |
| `0132` | [Maps: hand-drawn in Tiled, NOT AI-generated](decisions/0132-maps-hand-drawn-in-tiled-not-ai-generated.md) | May 2026 | — |
| `0133` | [Audio: vanilla FE8 soundtrack for MVP](decisions/0133-audio-vanilla-fe8-soundtrack-for-mvp.md) | May 2026 | — |
| `0134` | [Art: CUSTOM indexed-palette pixel art for every PC/recruit sprite part — portrait, map sprite, AND battle animation.](decisions/0134-art-custom-indexed-palette-pixel-art-for-every-pc.md) | 2026-06-01 | — |
| `0135` | [Guest (campaign-NPC) portraits: vendor by default, custom when the character recurs; injection is optional-by-file.](decisions/0135-guest-portraits-vendor-by-default-custom-when-the-character.md) | 2026-06-09 | — |
| `0136` | [Green NPC chwinga: per-CHARACTER override of a derived cast sprite, tinted by the green faction palette (#38,...](decisions/0136-green-npc-chwinga-per-character-override-of-a-derived.md) | 2026-07-30 | #38 |
| `0137` | [A luminance recolour can collide two ROLES on one index — check the roles, not just the ramp (#24).](decisions/0137-a-luminance-recolour-can-collide-two-roles-on-one.md) | 2026-06-16 | #21 #24 |
| `0138` | [Item reflavor = global name + icon swap per item id; the cast's per-unit name: fields are documentation only (#21,...](decisions/0138-item-reflavor-global-name-icon-swap-per-item-id.md) | 2026-06-16 | #21 |
| `0139` | [Map-sprite EDITING surface + geometry/animation read from the decomp (2026-06-05).](decisions/0139-map-sprite-editing-surface-geometry-animation-read-from-the.md) | 2026-06-05 | — |
| `0140` | [Cutscene art: portrait-based dialogue only for MVP](decisions/0140-cutscene-art-portrait-based-dialogue-only-for-mvp.md) | May 2026 | — |
| `0141` | [Maps: one community winter tileset + Tiled layouts, inserted decomp-native](decisions/0141-maps-one-community-winter-tileset-tiled-layouts-inserted-decomp.md) | 2026-06-07 | — |
| `0142` | [Winter retiles preserve the vanilla artists' forest sequences as a strict generation AND import invariant.](decisions/0142-winter-retiles-preserve-the-vanilla-artists-forest-sequences-as.md) | 2026-07-20 | — |
| `0143` | [Tilesets stay coherent; Snowy Bern may borrow only Super Fields' complete Snag family.](decisions/0143-tilesets-stay-coherent-snowy-bern-may-borrow-only-super.md) | 2026-07-20 | #24 |
| `0144` | [Adopting non-FE sprite sources (Basil/Oddish)](decisions/0144-adopting-non-fe-sprite-sources.md) | 2026-07-16 | — |
| `0145` | [Adopting sprites, part 2 — Lupin (Lycanroc) + Sahnar (spectral skeleton)](decisions/0145-adopting-sprites-part-2-lupin-sahnar.md) | 2026-07-17 | — |
| `0333` | [Custom sound effects append to gSongTable, and ch06's Messie cries with Kyogre's voice](decisions/0333-custom-sound-effects-append-to-gsongtable.md) | 2026-10-09 | #26 |
| `0334` | [Text types out silently: no typing sound anywhere](decisions/0334-text-types-out-silently.md) | 2026-10-09 | #26 |
| `0335` | [Music is chosen by ear, in a Sound Room audition build](decisions/0335-music-is-chosen-by-ear-in-a-sound-room-audition-build.md) | 2026-10-09 | #26 |
| `0336` | [A chapter plays its vanilla twin's music](decisions/0336-a-chapter-plays-its-vanilla-twin-s-music.md) | 2026-10-09 | #26 |
| `0338` | [Our still busts draw their top corners (engine patch 0018)](decisions/0338-still-busts-draw-their-top-corners.md) | 2026-10-10 | #471 |
| `0341` | [ch07 rides snowy-bern; the castle it lacks is ported in from snowy-fields](decisions/0341-ch07-bremen-rides-snowy-bern-with-a-ported-castle.md) | 2026-10-11 | #27 |
| `0362` | [A reskin plays as its base class](decisions/0362-a-reskin-plays-as-its-base-class.md) | 2026-10-22 | #21 #510 |

---

## Class Mapping & Promotions

| | decision | date | issues |
|---|---|---|---|
| `0146` | [A reskin is resolved by its SLOT, never by the class it clones](decisions/0146-a-reskin-is-resolved-by-its-slot-never-by.md) | 2026-09-02 | #347 |
| `0147` | [Growths + starting weapon ranks: copied from a class-matched vanilla "stat donor" unit](decisions/0147-growths-starting-weapon-ranks-copied-from-a-class-matched.md) | 2026-06-04 | — |
| `0148` | [Base classes](decisions/0148-base-classes.md) | 2026-05-30 | — |
| `0149` | [Pepperjack & Brie are vanilla FE8 map ballistae (siege the party mans), NOT roster recruits](decisions/0149-pepperjack-brie-are-vanilla-fe8-map-ballistae-not-roster.md) | 2026-06-20 | — |
| `0150` | [Promotions are FE8's vanilla BRANCHED choice (the player picks at the Master Seal)](decisions/0150-promotions-are-fe8-s-vanilla-branched-choice.md) | 2026-05-30 | — |
| `0151` | [Sclorbo: stock Priest → Bishop (staff healer; attack tomes at promotion)](decisions/0151-sclorbo-stock-priest-bishop.md) | 2026-05-29 | — |
| `0152` | [Rootis: stock Mage → Sage / Mage Knight](decisions/0152-rootis-stock-mage-sage-mage-knight.md) | 2026-05-29 | — |
| `0153` | [FE stat column folds 5e stats to FE stats](decisions/0153-fe-stat-column-folds-5e-stats-to-fe-stats.md) | 2026-05-27 | — |
| `0154` | [Wolfram & RBG are NOT casters](decisions/0154-wolfram-rbg-are-not-casters.md) | 2026-05-29 | — |
| `0155` | [The promotion seam (Ch 8 → 9): foreshadow in the MVP, pay off at Revel's End](decisions/0155-the-promotion-seam-foreshadow-in-the-mvp-pay-off.md) | 2026-05-31 | — |

---

## Story & Dialogue

| | decision | date | issues |
|---|---|---|---|
| `0156` | [Tutorial-parity is a standing guardrail, not a one-time map.](decisions/0156-tutorial-parity-is-a-standing-guardrail-not-a-one.md) | 2026-06-21 | — |
| `0157` | [Faceless narration/asides always ride an opaque SOLOTEXTBOXSTART box, never the translucent talk window (#58).](decisions/0157-faceless-narration-asides-always-ride-an-opaque-solotextboxstart-box.md) | 2026-06-20 | #58 |
| `0158` | [Dialogue is co-written via the dialogue-pass skill: voice bibles → beats → 2–3 variants per beat, Nicolas picks.](decisions/0158-dialogue-is-co-written-via-the-dialogue-pass-skill.md) | 2026-06-09 | — |
| `0159` | [MINE THE CORPUS BEFORE WRITING A LINE — this is now step 0 of the drafting loop, not advice.](decisions/0159-mine-the-corpus-before-writing-a-line-this-is.md) | 2026-07-23 | — |
| `0160` | [Villain voice is grounded in FE8's own script, and contrasting clichés are banned.](decisions/0160-villain-voice-is-grounded-in-fe8-s-own-script.md) | 2026-07-23 | — |
| `0161` | [Dialogue-pass craft learnings (2026-07-23, ch05 opening) — folded into the skill's Craft check.](decisions/0161-dialogue-pass-craft-learnings-folded-into-the-skill-s.md) | 2026-07-23 | — |
| `0162` | [New-game opening sequence: three exclusive content layers, written in story order.](decisions/0162-new-game-opening-sequence-three-exclusive-content-layers-written.md) | 2026-06-09 | — |
| `0163` | [Lore crawl rides vanilla's seven-slide proc untouched; slides are re-rendered PNGs, gated by MONTAGE=1.](decisions/0163-lore-crawl-rides-vanilla-s-seven-slide-proc-untouched.md) | 2026-06-10 | — |
| `0164` | [Build the two flavours with tools/build.sh test|dist — a plain make after build_campaign --montage silently clobbers...](decisions/0164-build-the-two-flavours-with-tools-build-sh-test.md) | 2026-06-17 | — |
| `0165` | [World-map tour rides vanilla's drawn-map slot with two Icewind Dale backdrops, selected by a free mask bit.](decisions/0165-world-map-tour-rides-vanilla-s-drawn-map-slot.md) | 2026-06-10 | #29 #43 |
| `0166` | [Sephek Kaltro arc — distinct from Ravisin; ch02 plants the breadcrumb; reckoning held for Act II.](decisions/0166-sephek-kaltro-arc-distinct-from-ravisin-ch02-plants-the.md) | 2026-07-05 | #125 |
| `0167` | [Marty's "spore covenant" is retired — a thread that reads well in a bible and never reached a beat](decisions/0167-marty-s-spore-covenant-is-retired-a-thread-that.md) | 2026-07-29 | — |
| `0168` | [Vanilla's "if the escort died" cutscene is the same scene's BACK HALF — so our branch is cheap](decisions/0168-vanilla-s-if-the-escort-died-cutscene-is-the.md) | 2026-07-30 | — |
| `0169` | [A recruit-gated scene block goes MID-scene, never on the button](decisions/0169-a-recruit-gated-scene-block-goes-mid-scene-never.md) | 2026-07-30 | — |
| `0323` | [ch01 teaches terrain healing in dialogue, and unlocks the Guide on every difficulty](decisions/0323-ch01-teaches-terrain-heal-in-dialogue-and-unlocks-the-guide.md) | 2026-10-02 | #21 #135 |
| `0331` | [A minor NPC speaks the twin's village line, in the book's voice](decisions/0331-a-minor-npc-speaks-the-twin-s-village-line.md) | 2026-10-07 | #26 |
| `0332` | [Bremen hires the party to kill Messie, and the Frostmaiden's plan waits for ch07](decisions/0332-bremen-hires-the-party-to-kill-messie.md) | 2026-10-08 | #26 #27 |
| `0337` | [Nerra speaks in battle, and retreats instead of dying](decisions/0337-nerra-speaks-and-retreats.md) | 2026-10-10 | #26 |
| `0339` | [ch06 ends on Messie; the docks and the rescued crews open ch07](decisions/0339-ch06-ends-on-messie-and-the-docks-open-ch07.md) | 2026-10-10 | #26 #27 |
| `0346` | [A cast member's help text is its own](decisions/0346-a-cast-member-s-help-text-is-its-own.md) | 2026-10-15 | #493 |

---

## Operational Gotchas (durable)

_Moved here from `HANDOFF.md` 2026-07-02 (audit): these are durable engineering constraints, not
session state. `HANDOFF.md` points here._

| | decision | date | issues |
|---|---|---|---|
| `0170` | [A guard that stops guarding fails silently, and green is what that looks like](decisions/0170-a-guard-that-stops-guarding-fails-silently-and-green.md) | 2026-09-02 | — |
| `0171` | [A duplicate top-level def disables the earlier one and says nothing](decisions/0171-a-duplicate-top-level-def-disables-the-earlier-one.md) | 2026-09-02 | — |
| `0172` | [AI behaviour is MEASURED and REPORTED, not weighted into threat](decisions/0172-ai-behaviour-is-measured-and-reported-not-weighted-into.md) | 2026-09-03 | #344 |
| `0173` | [A deadline that measures the MACHINE is not a deadline](decisions/0173-a-deadline-that-measures-the-machine-is-not-a.md) | 2026-09-02 | #345 |
| `0174` | [A message id written as a bare literal now registers itself](decisions/0174-a-message-id-written-as-a-bare-literal-now.md) | 2026-09-02 | #346 |
| `0175` | [A retile inherits vanilla's GIFT PLACEMENT, not just its terrain](decisions/0175-a-retile-inherits-vanilla-s-gift-placement-not-just.md) | 2026-08-07 | #25 |
| `0176` | [Generated art is CONVERTED by the injector, never left for make](decisions/0176-generated-art-is-converted-by-the-injector-never-left.md) | 2026-08-07 | #245 |
| `0177` | [Vanilla prose is a legitimate PLACEHOLDER; vanilla wiring is not](decisions/0177-vanilla-prose-is-a-legitimate-placeholder-vanilla-wiring-is.md) | 2026-08-07 | #25 |
| `0178` | [Campaign-owned EVENT SCRIPTS, same as tables](decisions/0178-campaign-owned-event-scripts-same-as-tables.md) | 2026-08-07 | #25 |
| `0179` | [Campaign rosters live in campaign-named symbols](decisions/0179-campaign-rosters-live-in-campaign-named-symbols.md) | 2026-08-07 | #25 |
| `0180` | [Owning the symbol means owning the POINTER](decisions/0180-owning-the-symbol-means-owning-the-pointer.md) | 2026-08-07 | #25 |
| `0181` | [A CHAPTER_L_ label is resolved by VALUE, never spelled from a number](decisions/0181-a-chapterl-label-is-resolved-by-value-never-spelled.md) | 2026-08-07 | #25 |
| `0182` | [A dead message id is proven by USE, not by an empty body](decisions/0182-a-dead-message-id-is-proven-by-use-not.md) | 2026-08-08 | #25 |
| `0183` | [A host block is not the whole id budget — sweep the neighbourhood](decisions/0183-a-host-block-is-not-the-whole-id-budget.md) | 2026-08-13 | #25 |
| `0184` | [A cutscene's CHANNEL is inherited from the twin, not chosen](decisions/0184-a-cutscene-s-channel-is-inherited-from-the-twin.md) | 2026-08-13 | #25 |
| `0185` | [Text_BG is not a spelling of BACG — it is a CALL with a fade cycle on both ends](decisions/0185-textbg-is-not-a-spelling-of-bacg-it-is.md) | 2026-08-13 | — |
| `0186` | [A reporting artifact outlived the note that named it: the ch05 endings](decisions/0186-a-reporting-artifact-outlived-the-note-that-named-it.md) | 2026-08-19 | #25 |
| `0187` | [CHECK_ALIVE answers for a unit in ANY faction — so a recruit needs its FLAG too](decisions/0187-checkalive-answers-for-a-unit-in-any-faction-so.md) | 2026-08-19 | #25 |
| `0188` | [A conditional block inside a scene is a WHOLE second copy, not a spliced beat](decisions/0188-a-conditional-block-inside-a-scene-is-a-whole.md) | 2026-08-19 | #25 |
| `0189` | [Neither ch05 ending branches on Lupin: an ENCOUNTER is not a RECRUIT](decisions/0189-neither-ch05-ending-branches-on-lupin-an-encounter-is.md) | 2026-08-19 | #25 |
| `0190` | [The test, for any future line: does the player necessarily ENCOUNTER the thing it names?](decisions/0190-the-test-for-any-future-line-does-the-player.md) | 2026-08-19 | — |
| `0191` | [A portrait SLOT name is not a face TAG, and the near-miss is silent](decisions/0191-a-portrait-slot-name-is-not-a-face-tag.md) | 2026-08-13 | #25 |
| `0192` | ["Did the player recruit them?" is CHECK_ALIVE, and it needs no flag](decisions/0192-did-the-player-recruit-them-is-checkalive-and-it.md) | 2026-08-13 | #25 |
| `0193` | [The --ch05-boot ROM can only ever play the NO-Lupin arm](decisions/0193-the-ch05-boot-rom-can-only-ever-play-the.md) | 2026-08-13 | #25 |
| `0194` | [A glued em-dash still has to FIT](decisions/0194-a-glued-em-dash-still-has-to-fit.md) | 2026-08-13 | #25 |
| `0195` | [The alive arm needed a LEVER, and the boot seed was a second reason it had none](decisions/0195-the-alive-arm-needed-a-lever-and-the-boot.md) | 2026-08-14 | #25 |
| `0196` | [A reskin keeps its donor's CLASS NAME, and that is the intent](decisions/0196-a-reskin-keeps-its-donor-s-class-name-and.md) | 2026-08-21 | — |
| `0197` | [We wrapped on-map talk at 29 CHARACTERS; the engine measures PIXELS](decisions/0197-we-wrapped-on-map-talk-at-29-characters-the.md) | 2026-08-21 | — |
| `0198` | [Two arms of one branch can be the same LENGTH — so box count is not a witness](decisions/0198-two-arms-of-one-branch-can-be-the-same.md) | 2026-08-21 | #25 |
| `0199` | [The last two CHECK_ALIVE states, proved](decisions/0199-the-last-two-checkalive-states-proved.md) | 2026-08-21 | #25 |
| `0200` | [A page break is AUTHORED, and vanilla is the reason](decisions/0200-a-page-break-is-authored-and-vanilla-is-the.md) | 2026-08-21 | #25 |
| `0201` | [A letterbox mat is not picture, and a CENTRE crop keeps half of it](decisions/0201-a-letterbox-mat-is-not-picture-and-a-centre.md) | 2026-08-14 | #25 |
| `0202` | [Inheriting a channel is not inheriting a POSITION: scene 5 plays after PREP](decisions/0202-inheriting-a-channel-is-not-inheriting-a-position-scene.md) | 2026-08-14 | #25 |
| `0203` | [A fallback line chosen as PROSE has not been boxed](decisions/0203-a-fallback-line-chosen-as-prose-has-not-been.md) | 2026-08-14 | #25 |
| `0204` | [A face that never speaks must be PRELOADED, and podium rungs overlap](decisions/0204-a-face-that-never-speaks-must-be-preloaded-and.md) | 2026-08-14 | #25 |
| `0205` | [A unit's LOAD tile is not its POST, and the difference cost us the arena](decisions/0205-a-unit-s-load-tile-is-not-its-post.md) | 2026-08-14 | #25 |
| `0206` | [AI parity can hide in a GLOBAL table, not in the unit's own bytes](decisions/0206-ai-parity-can-hide-in-a-global-table-not.md) | 2026-08-14 | #25 |
| `0207` | [A terrain byte is not a picture: pan to the thing before you shoot](decisions/0207-a-terrain-byte-is-not-a-picture-pan-to.md) | 2026-08-14 | #25 |
| `0208` | [A GENERATED COMMENT is part of the script it describes](decisions/0208-a-generated-comment-is-part-of-the-script-it.md) | 2026-08-14 | #25 |
| `0209` | [CI runs make test BEFORE it mocks baserom.gba (2026-07, #23)](decisions/0209-ci-runs-make-test-before-it-mocks-baserom-gba.md) | — | #23 |
| `0210` | [Prove a menu action by its SEMANTIC command, not by resemblance](decisions/0210-prove-a-menu-action-by-its-semantic-command-not.md) | 2026-08-11 | #25 |
| `0211` | [A CHAPTER costs local slots, so a chapter gets its own chunk](decisions/0211-a-chapter-costs-local-slots-so-a-chapter-gets.md) | 2026-08-24 | #314 |
| `0212` | [The headroom guard measured one file correctly BY ACCIDENT](decisions/0212-the-headroom-guard-measured-one-file-correctly-by-accident.md) | 2026-08-24 | #327 |
| `0213` | [A CHAPTER is not what was filling harness.lua](decisions/0213-a-chapter-is-not-what-was-filling-harness-lua.md) | 2026-08-24 | #327 |
| `0214` | [A scenario is DECLARED by the chapter it tests](decisions/0214-a-scenario-is-declared-by-the-chapter-it-tests.md) | 2026-08-24 | #314 |
| `0215` | [A scenario written against the old design will FAIL ON SUCCESS](decisions/0215-a-scenario-written-against-the-old-design-will-fail.md) | 2026-08-14 | #25 |
| `0216` | [A vendored anim's palette is a BY-EYE call, so it gets an editor, not a function](decisions/0216-a-vendored-anim-s-palette-is-a-by-eye.md) | 2026-08-17 | #25 |
| `0217` | [ch06 departs from its donor's terrain in 21 declared cells, and replaces forest composition wholesale](decisions/0217-ch06-departs-from-its-donor-s-terrain-in-21.md) | 2026-08-28 | #26 |
| `0218` | [A LOCK has a DATE, and facts settled after it still apply](decisions/0218-a-lock-has-a-date-and-facts-settled-after.md) | 2026-08-19 | #25 #293 |
| `0219` | [A battle anim carries FOUR palettes and the engine picks one; ours are four copies](decisions/0219-a-battle-anim-carries-four-palettes-and-the-engine.md) | 2026-08-20 | #25 |
| `0220` | [recordenemy baits by REACH OVERLAP, not by melee — an archer can be benched](decisions/0220-recordenemy-baits-by-reach-overlap-not-by-melee-an.md) | 2026-08-20 | #25 |
| `0221` | [mapfull was chapter-generic in name and ch03-shaped in fact](decisions/0221-mapfull-was-chapter-generic-in-name-and-ch03-shaped.md) | 2026-08-20 | #25 |
| `0222` | [The TESTCH bench is bounded by SMS VRAM, not by its tile row](decisions/0222-the-testch-bench-is-bounded-by-sms-vram-not.md) | 2026-08-19 | #25 |
| `0223` | [A community map sprite is keyed on GREEN, not on index 0](decisions/0223-a-community-map-sprite-is-keyed-on-green-not.md) | 2026-08-17 | #25 |
| `0224` | [Ravisin's map sprite rides SCRIPTED_NEUTRAL_SPRITES, boss or not](decisions/0224-ravisin-s-map-sprite-rides-scriptedneutralsprites-boss-or-not.md) | 2026-08-17 | #25 |
| `0225` | [An artifact is not its inputs — verify the FILE you are shipping](decisions/0225-an-artifact-is-not-its-inputs-verify-the-file.md) | 2026-08-14 | #25 |
| `0226` | [The "one output path" half bit again, sequentially rather than concurrently (2026-08-19, #25).](decisions/0226-the-one-output-path-half-bit-again-sequentially-rather.md) | 2026-08-19 | #25 |
| `0227` | [An FEditor L is an authoring bracket, not an instruction](decisions/0227-an-feditor-l-is-an-authoring-bracket-not-an.md) | 2026-08-08 | #25 |
| `0228` | [Arming the HP depletion is not LANDING it](decisions/0228-arming-the-hp-depletion-is-not-landing-it.md) | 2026-08-08 | #25 |
| `0229` | [A donor row is completed for the CLASS, not for the unit that lands it](decisions/0229-a-donor-row-is-completed-for-the-class-not.md) | 2026-08-08 | #25 |
| `0230` | [A green recruit's TILE is load-bearing, and getting it wrong has no symptom (#25).](decisions/0230-a-green-recruit-s-tile-is-load-bearing-and.md) | 2026-08-08 | #25 |
| `0231` | [Wiring a recruit and PROVING it are different jobs, and the passing scenario proved nothing.](decisions/0231-wiring-a-recruit-and-proving-it-are-different-jobs.md) | 2026-08-08 | #25 |
| `0232` | [The village-raid race is four vanilla parts, and ch05 shipped none of them (#25)](decisions/0232-the-village-raid-race-is-four-vanilla-parts-and.md) | 2026-08-09 | #25 |
| `0233` | [5. Which ID SPACE a sound comes from, before which sound.](decisions/0233-5-which-id-space-a-sound-comes-from-before.md) | 2026-08-10 | — |
| `0234` | [A cache can be right for the wrong reason, and only the artifact says which.](decisions/0234-a-cache-can-be-right-for-the-wrong-reason.md) | 2026-08-13 | #255 |
| `0235` | [WHEN a scope is hashed is the whole feature. Hashing at the end of the build undid it.](decisions/0235-when-a-scope-is-hashed-is-the-whole-feature.md) | 2026-08-13 | #255 |
| `0236` | [Reading a VANILLA tileset's art: the committed object sheet is an INVERTED grayscale PNG](decisions/0236-reading-a-vanilla-tileset-s-art-the-committed-object.md) | 2026-08-10 | #24 |
| `0237` | [A wash-out is a CHROMA failure, and our checks all measured luminance](decisions/0237-a-wash-out-is-a-chroma-failure-and-our.md) | 2026-08-12 | #265 |
| `0238` | [Composition needs the base ROM; config loading must not](decisions/0238-composition-needs-the-base-rom-config-loading-must-not.md) | 2026-08-12 | #265 |
| `0239` | [Reading a vanilla BG asset offline: tools/rom_bg_preview.py, and TSA is not always LZ77](decisions/0239-reading-a-vanilla-bg-asset-offline-tools-rombgpreview-py.md) | 2026-08-12 | #265 |
| `0240` | [The injector was slow in Python, not in work](decisions/0240-the-injector-was-slow-in-python-not-in-work.md) | 2026-08-13 | #274 |
| `0241` | [A battle anim binds to a CHARACTER, not to the cast](decisions/0241-a-battle-anim-binds-to-a-character-not-to.md) | 2026-08-15 | #25 |
| `0242` | [A name needs a STRING, not a character slot](decisions/0242-a-name-needs-a-string-not-a-character-slot.md) | 2026-08-15 | #25 |
| `0243` | [convertible prices a fight the player declines — name the chapter after it and they won't](decisions/0243-convertible-prices-a-fight-the-player-declines-name-the.md) | 2026-08-15 | #25 |
| `0244` | [One unit can BE the parity overage, and the band will hide it](decisions/0244-one-unit-can-be-the-parity-overage-and-the.md) | 2026-08-15 | #25 |
| `0245` | [The role check has to read the personal line; the aggregate cannot yet](decisions/0245-the-role-check-has-to-read-the-personal-line.md) | 2026-08-15 | #25 |
| `0246` | [A test below unittest.main() is not a test](decisions/0246-a-test-below-unittest-main-is-not-a-test.md) | 2026-08-15 | — |
| `0247` | [A skip guard must key on a symbol only WE write](decisions/0247-a-skip-guard-must-key-on-a-symbol-only.md) | 2026-08-16 | #25 |
| `0248` | [The rule: a guard that asks "has our injection happened?" must name something only WE emit.](decisions/0248-the-rule-a-guard-that-asks-has-our-injection.md) | 2026-08-16 | #286 |
| `0249` | [A boss on a vanilla SLOT already has its line — measure what deploys](decisions/0249-a-boss-on-a-vanilla-slot-already-has-its.md) | 2026-08-16 | #284 |
| `0250` | [Riding a slot is not enough — the slot has to survive the build, and one does not.](decisions/0250-riding-a-slot-is-not-enough-the-slot-has.md) | 2026-08-16 | #284 |
| `0251` | [A zero is a cliff, not a measurement — the aggregate reads the real article](decisions/0251-a-zero-is-a-cliff-not-a-measurement-the.md) | 2026-08-16 | #285 |
| `0252` | [One death quote per character](decisions/0252-one-death-quote-per-character.md) | 2026-08-16 | #25 |
| `0253` | [A ground array holds index + 1, and nobody was reading the ground](decisions/0253-a-ground-array-holds-index-1-and-nobody-was.md) | 2026-08-16 | #25 #65 |
| `0254` | [A scene is readable without a ROM, and a press count is read off the BODY](decisions/0254-a-scene-is-readable-without-a-rom-and-a.md) | 2026-08-23 | #311 |
| `0255` | [Three traps the reader had to be taught, each of which renders a plausible wrong scene:](decisions/0255-three-traps-the-reader-had-to-be-taught-each.md) | 2026-08-23 | — |
| `0256` | [A chapter's status is DERIVED, and HANDOFF stops carrying it](decisions/0256-a-chapter-s-status-is-derived-and-handoff-stops.md) | 2026-08-23 | #312 |
| `0257` | [Three things it found on the day it was built:](decisions/0257-three-things-it-found-on-the-day-it-was.md) | 2026-08-23 | — |
| `0258` | [Every ChapterEventGroup field is WRITTEN or DECLARED-INHERITED](decisions/0258-every-chaptereventgroup-field-is-written-or-declared-inherited.md) | 2026-08-23 | #313 |
| `0259` | [A base-map LABEL is prose — the donor is DERIVED](decisions/0259-a-base-map-label-is-prose-the-donor-is.md) | 2026-08-26 | #26 |
| `0260` | [Three ways the naive version of this lies, all handled in the tool and all worth knowing:](decisions/0260-three-ways-the-naive-version-of-this-lies-all.md) | 2026-08-26 | — |
| `0261` | [A map sprite is 32x32 or it is nothing](decisions/0261-a-map-sprite-is-32x32-or-it-is-nothing.md) | 2026-08-26 | #26 |
| `0262` | [The DONOR and the BAR are different chapters, and ch06 makes that explicit](decisions/0262-the-donor-and-the-bar-are-different-chapters-and.md) | 2026-08-28 | #26 |
| `0263` | [Messie is a cutscene, not a boss](decisions/0263-messie-is-a-cutscene-not-a-boss.md) | 2026-08-29 | — |
| `0264` | [The AI is in the UnitDefs, so it is DERIVED](decisions/0264-the-ai-is-in-the-unitdefs-so-it-is.md) | 2026-08-29 | — |
| `0265` | [A donor carries its AI, so there is nothing left to allowlist](decisions/0265-a-donor-carries-its-ai-so-there-is-nothing.md) | 2026-08-31 | #335 |
| `0266` | [Permadeath is a combat rule, not a narrative one](decisions/0266-permadeath-is-a-combat-rule-not-a-narrative-one.md) | 2026-08-29 | — |
| `0267` | [The FE-Repo is READ, not grepped](decisions/0267-the-fe-repo-is-read-not-grepped.md) | 2026-08-29 | — |
| `0268` | [ch06's boats sit in POCKETS, because a village is a body you cannot walk into and a door you visit it from](decisions/0268-ch06-s-boats-sit-in-pockets-because-a-village.md) | 2026-09-03 | #26 |
| `0269` | [Vanilla Ch6's urgency is TRAVEL TIME, not a fuse](decisions/0269-vanilla-ch6-s-urgency-is-travel-time-not-a.md) | 2026-09-03 | #26 |
| `0270` | [A rescue clock is a HIT RATE, so a scenario MEASURES it and never asserts it](decisions/0270-a-rescue-clock-is-a-hit-rate-so-a.md) | 2026-09-04 | #26 |
| `0271` | [AI_B is the APPROACH and AI_A is the ACTION, and the moving half is AI_A](decisions/0271-aib-is-the-approach-and-aia-is-the-action.md) | 2026-09-04 | #26 |
| `0272` | [A reach number measured on an EMPTY MAP is a claim about terrain, not about the chapter](decisions/0272-a-reach-number-measured-on-an-empty-map-is.md) | 2026-09-04 | #26 |
| `0273` | [Two do-not-attack lists are not one mechanism, and they have different invariants](decisions/0273-two-do-not-attack-lists-are-not-one-mechanism.md) | 2026-09-04 | #26 |
| `0274` | [A reachability gate that skips reinforcements is grading the opening board, not the chapter](decisions/0274-a-reachability-gate-that-skips-reinforcements-is-grading-the.md) | 2026-09-04 | #26 |
| `0275` | [A parity ratio does not say how much of the twin it COPIED, so mirror% says it](decisions/0275-a-parity-ratio-does-not-say-how-much-of.md) | 2026-09-04 | #367 |
| `0276` | [What asking "what is a body" found: ch02 was never counting its own wave](decisions/0276-what-asking-what-is-a-body-found-ch02-was.md) | — | — |
| `0277` | [A rescue-fuse FORECAST is the reusable question, and it is not a danger grid](decisions/0277-a-rescue-fuse-forecast-is-the-reusable-question-and.md) | 2026-09-05 | #26 #367 |
| `0278` | [A map's tileset has one home, and it is the one the BUILD reads](decisions/0278-a-map-s-tileset-has-one-home-and-it.md) | 2026-09-06 | #26 |
| `0279` | [A check that could not RUN is not a check that passed](decisions/0279-a-check-that-could-not-run-is-not-a.md) | 2026-09-15 | #372 |
| `0280` | [The tileset's one home had three more callers, and they were the ones writing TILES](decisions/0280-the-tileset-s-one-home-had-three-more-callers.md) | 2026-09-16 | #374 |
| `0281` | [Three routes to one sidecar, and the fix is that they must AGREE](decisions/0281-three-routes-to-one-sidecar-and-the-fix-is.md) | 2026-09-16 | #373 |
| `0282` | [A read that never changes is read ONCE, and ours was read 114 times](decisions/0282-a-read-that-never-changes-is-read-once-and.md) | 2026-09-17 | #380 |
| `0283` | [Work that does not depend on other work should not wait for it](decisions/0283-work-that-does-not-depend-on-other-work-should.md) | 2026-09-17 | #382 |
| `0286` | [ccache cannot wrap this build, and make green is already near its floor](decisions/0286-ccache-cannot-wrap-this-build-and-make-green-is.md) | 2026-09-17 | #382 |
| `0287` | [A banner is not a domain boundary, and the gate for moving code is its OUTPUT](decisions/0287-a-banner-is-not-a-domain-boundary.md) | 2026-09-17 | #389 |
| `0290` | [A hosted chapter DECLARES its fog, and that was the last field it could inherit](decisions/0290-a-hosted-chapter-declares-its-fog.md) | 2026-09-17 | #365 |
| `0292` | [A scene LOADs the PLAYER CHARACTERS it stages, and only those need it](decisions/0292-a-scene-loads-the-player-characters-it-stages.md) | 2026-09-17 | #337 |
| `0293` | [The keyless-sidecar default already had a home, and five copies had been made anyway](decisions/0293-the-keyless-sidecar-default-had-a-home-and-five-copies.md) | 2026-09-17 | #377 |
| `0294` | [An inherited scene runs only if something still POINTS at it, and five of them no longer do](decisions/0294-an-inherited-scene-runs-only-if-something-still-points-at-it.md) | 2026-09-18 | #398 #337 |
| `0297` | [The injector is every file of it, and it has ONE source reader](decisions/0297-the-injector-is-every-file-of-it-and-has-one-source-reader.md) | 2026-09-30 | #389 |
| `0299` | [CI caches the VANILLA decomp build, and the mock base ROM is seeded](decisions/0299-ci-caches-the-vanilla-decomp-build.md) | 2026-09-30 | #416 |
| `0300` | [The injector is a package, build_campaign.py is its CLI, and a chapter's public ids are a leaf](decisions/0300-the-injector-is-a-package-and-build-campaign-is-its-cli.md) | 2026-09-30 | #389 |
| `0301` | [The mtime rewind keys off what make COMPILED, not what the injector last wrote](decisions/0301-the-mtime-rewind-keys-off-what-make-compiled.md) | 2026-09-30 | #416 |
| `0302` | [The ROM is built in build/fireemblem8u, a git worktree of the submodule; the submodule stays vanilla](decisions/0302-the-rom-is-built-in-a-worktree-of-the-submodule.md) | 2026-09-30 | #408 |
| `0303` | [CI caches the INJECTED build with its compiled record, and pins agbcc's headers](decisions/0303-ci-caches-the-injected-build.md) | 2026-10-01 | #408 |
| `0304` | [Injection steps declare what they write and need; the build holds them to it](decisions/0304-injection-steps-declare-what-they-write-and-need.md) | 2026-10-01 | #409 |
| `0305` | [The engine changes are a patch series in this repo, not Python string patches (and not yet a fork)](decisions/0305-the-engine-changes-are-a-patch-series.md) | 2026-10-01 | #410 |
| `0306` | [A new message is a name; the build numbers it past vanilla's table](decisions/0306-a-new-message-is-a-name-the-build-numbers-it.md) | 2026-10-01 | #411 |
| `0307` | [The chapter YAML has a schema, checked when the file is loaded](decisions/0307-the-chapter-yaml-has-a-schema-checked-at-load.md) | 2026-10-01 | #411 |
| `0308` | [A hosted chapter's frame starts blank; keeping a donor field is declared](decisions/0308-a-hosted-chapters-frame-starts-blank.md) | 2026-10-01 | #412 #302 |
| `0309` | [The fingerprint gate runs the configurations a change reaches](decisions/0309-the-fingerprint-gate-runs-the-configurations-a-change-reaches.md) | 2026-10-01 | #424 |
| `0340` | [A chapter injector writes no copy of a shared job](decisions/0340-a-chapter-injector-writes-no-copy-of-a-shared-job.md) | 2026-10-10 | #479 #302 #27 |
| `0366` | [The harness's emu is a write-counting guard, so a per-frame read memo cannot go stale](decisions/0366-the-harness-emu-is-a-write-counting-guard.md) | 2026-10-23 | #531 |
| `0367` | [Record and diagnostic scenarios are archived, not owed: a scene is filmed when it changes](decisions/0367-headed-scenarios-are-archived-not-owed.md) | 2026-10-24 | #538 #531 |
| `0378` | [A save state's units read offline, with no emulator run](decisions/0378-a-save-states-units-read-offline.md) | 2026-10-29 | #510 |
| `0391` | [A passing playtest run leaves no dir behind; failing ones are kept, the newest 20](decisions/0391-a-passing-run-leaves-no-dir-behind.md) | 2026-11-04 | #574 |
| `0394` | [The pre-commit hook runs only the unit tests a staged path can reach](decisions/0394-the-hook-runs-only-the-tests-a-staged-path-can-reach.md) | 2026-11-07 | #579 |
| `0428` | [A run's wall net never cuts the work it declared, and a cut campaign ends crashed](decisions/0428-a-runs-wall-net-never-cuts-the-work-it-declared-and-a-cut-campaign-ends-crashed.md) | 2026-11-19 | #665 #639 #510 |
| `0429` | [A worker log goes with its run dir: a passing run's at once, a failing run's the newest twenty](decisions/0429-a-worker-log-goes-with-its-run-dir-a-passing-runs-at-once-a-failing-runs-the-newest-twenty.md) | 2026-11-19 | #667 #574 #510 |

---

## Open Questions (not yet decided)

See `docs/PRD.md §13` for the full list. Key unresolved items:
- Signature moments for Marty, Meesmickle, Rootis, Sclorbo (Nicolas to recall)
- Velynne Harpell's arc (check published adventure)
- Sephek Kaltro — did he appear in the campaign?
- Messie's specific Bremen function (shop? services? quest-giver?)
- Unit struct save budget for D&D fields (audit in Phase 1, issue #10)
