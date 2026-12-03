# Manchego Stars

When a D&D campaign ends, the character sheets go in a drawer and the story lives on only in a group chat. Manchego Stars turns the *Rime of the Frostmaiden* campaign my friends and I played into a Game Boy Advance tactics game we can go back and play again. It's built on *Fire Emblem: The Sacred Stones* as a private, non-commercial ROM hack: the player characters become playable units with their own portraits, classes and dialogue, and the campaign's story becomes 21 chapters.

Built solo with Claude Code since May 2026, with over 50 quality checks and 3,000+ automated tests guarding every commit.

## ▶ Play it (playtesters)

**New here? Start with the [playtester guide →](docs/playtesters.md)** — install on your phone and,
the important part, **keep your progress when a new build drops**.

- **Get the build** — Nicolas shares a private link to the latest pre-patched `.gba` with the
  playtesters. (The game is distributed privately, not as a public download — see the guide.)
- **Play on** — Android **Pizza Boy GBA** or iOS **Delta**. Save **in-game** (not emulator save-states),
  and carry your `.sav` forward each update. Step-by-step for both emulators is in the guide.
- **Found a bug, balance gripe, or typo?** **[Open the feedback form →](https://github.com/NicoviGH/manchego-stars/issues/new?template=playtest_feedback.yml)** (a free GitHub account is needed to submit).

## Build from source

For developers building the ROM yourself. Run `tools/setup-toolchain.sh` (macOS) — it installs:
- Homebrew `arm-none-eabi-gcc` (binutils as/ld), `pkg-config`, `libpng`, `coreutils`, `python@3.12` (numpy/pillow/pyyaml)
- `agbcc` (GCC 2.95.1 for GBA) — built from source into `fireemblem8u/tools/agbcc`
- Base ROM: FE8 Sacred Stones (USA) — not included, not committed
- Content injection is **decomp-native** (`tools/build_campaign.py` edits the decomp source) — no Event Assembler / devkitARM required.

```sh
git submodule update --init --recursive
./fireemblem8u/scripts/quickstart.sh --rom /path/to/baserom.gba
make CAMPAIGN=rime-of-the-frostmaiden -j$(nproc)
```

## Docs

- [`docs/PRD.md`](docs/PRD.md) — full product requirements, architecture, roadmap
- [`docs/decisions.md`](docs/decisions.md) — settled design decisions
- [`CLAUDE.md`](CLAUDE.md) — agent conventions and session guide

## License & legal

A free, non-commercial fan project — not affiliated with or endorsed by Nintendo, Intelligent Systems, or Wizards of the Coast.

- **No ROM included.** You must supply your own legal copy of *Fire Emblem: The Sacred Stones* (USA) to build or play.
- Engine code derives from the `fireemblem8u` decompilation (© its respective authors).
- *Fire Emblem* and *Rime of the Frostmaiden*, and their assets, belong to their respective owners (Nintendo / Intelligent Systems; Wizards of the Coast). Original campaign writing and art are © their creators.
