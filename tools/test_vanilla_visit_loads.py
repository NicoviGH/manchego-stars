#!/usr/bin/env python3
"""Guard for ADR 0542: every vanilla visit that loads a unit, and no pillager beside it (#849).

ADR 0542 prices the death of a unit a remembered Visit loads as a rank, never as a bar to the
Visit. That is safe only while the village cannot be razed before the bot visits. A pillager
(a red whose AI_B script pillages: `gAi2ScriptTable` entries named Pillage, cp_data.c) in such a
chapter would race the bot to it. This reads the decomp at HEAD and fails loudly when:
- a House/Village visit whose script loads a unit (LOAD1-3 or a CALL into a loading script,
  followed through CALLs) is not on the list ADR 0542 names (a new one to replay and to price);
- a unit definition that visit's chapter loads carries a pillaging AI_B.

Run: python3 tools/test_vanilla_visit_loads.py
"""
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from inject import decomp                                             # noqa: E402

# ADR 0542's list: (event file stem, x, y) of every vanilla visit that loads a unit
KNOWN = {('ch4', 1, 11), ('ch12a', 5, 12), ('ch12b', 5, 5)}

VISIT = re.compile(r'\b(?:House|Village)\(\s*\w+\s*,\s*(\w+)\s*,\s*(\d+)\s*,\s*(\d+)\s*\)'
                   r'|\b(?:LOCA|VILL)\(\s*\w+\s*,\s*(\w+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,'
                   r'\s*TILE_COMMAND_VISIT\s*\)')
LOADS = re.compile(r'\bLOAD\w*\(')
CALLS = re.compile(r'\bCALL\(\s*(\w+)\s*\)')
UDEF = re.compile(r'\bUnitDef_\w+')


def loads_unit(label, scripts, seen=None):
    """Whether the event script `label` loads a unit, itself or through a script it CALLs."""
    seen = seen if seen is not None else set()
    if label in seen or label not in scripts:
        return False
    seen.add(label)
    body = scripts[label]
    return bool(LOADS.search(body)) or any(loads_unit(c, scripts, seen)
                                          for c in CALLS.findall(body))


def visit_loads(files, scripts):
    """{(stem, x, y)} of every House/Village whose script loads a unit."""
    out = set()
    for path, text in files.items():
        m = re.match(r'src/events/(\w+)-eventinfo\.h$', path)
        if not m:
            continue
        for v in VISIT.finditer(text):
            label, x, y = [g for g in v.groups() if g is not None]
            if loads_unit(label, scripts):
                out.add((m.group(1), int(x), int(y)))
    return out


def ai_macros(text):
    """{NAME: [int, ...]} of AI_Helpers.h's `#define NAME a,b,...` (a list of ints)."""
    out = {}
    for name, body in re.findall(r'#define\s+(\w+)\s+([0-9A-Fa-fx,\s]+?)\s*(?://.*)?$', text, re.M):
        vals = [v.strip() for v in body.split(',') if v.strip()]
        try:
            out[name] = [int(v, 0) for v in vals]
        except ValueError:
            pass
    return out


def ai_values(field, macros):
    """`.ai = {...}`'s tokens expanded: a number, or a macro's list of numbers. An unknown name
    raises: a guard that cannot read an AI must not read it as harmless."""
    out = []
    for tok in [t.strip() for t in field.split(',') if t.strip()]:
        if tok in macros:
            out.extend(macros[tok])
        else:
            out.append(int(tok, 0))
    return out


def pillage_ai2(cp_data):
    """The AI_B indices whose script pillages (gAi2ScriptTable's Pillage entries)."""
    return {int(i, 16) for i in re.findall(r'\[AI_B_([0-9A-F]{2})\]\s*=\s*\w*Pillage\w*', cp_data)}


def pillagers(stem, files, udefs, macros, pillage):
    """The unit definitions `stem`'s event script loads (LOAD1-3, or SVAL into a reinforce
    CALL) whose AI_B pillages: [(udef, ai2)]."""
    script = files.get('src/events/%s-eventscript.h' % stem, '')
    out = []
    for name in sorted(set(UDEF.findall(script))):
        m = re.search(r'\b%s\[\]\s*=\s*\{(.*?)\n\};' % re.escape(name), udefs, re.S)
        for ai in re.findall(r'\.ai\s*=\s*\{([^}]*)\}', m.group(1) if m else ''):
            vals = ai_values(ai, macros)
            if len(vals) > 1 and vals[1] in pillage:
                out.append((name, vals[1]))
    return out


class VanillaVisitLoads(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.files = decomp.vanilla_event_files()
        # the chapter files' scripts, and the shared ones they CALL (EventScr_LoadReinforce)
        cls.scripts = dict(decomp.vanilla_event_scripts())
        cls.scripts.update(decomp.event_scripts(
            decomp.vanilla_decomp_text('src/events_script_utils.c')))
        cls.udefs = decomp.vanilla_decomp_text('src/events_udefs.c')
        cls.macros = ai_macros(decomp.vanilla_decomp_text('include/EA_Standard_Library/AI_Helpers.h'))
        cls.pillage = pillage_ai2(decomp.vanilla_decomp_text('src/cp_data.c'))

    def test_the_pillage_scripts_are_read(self):
        self.assertEqual(self.pillage, {0x04, 0x05, 0x11})

    def test_every_visit_that_loads_a_unit_is_adr_0542s(self):
        self.assertEqual(visit_loads(self.files, self.scripts), KNOWN,
                         'a vanilla visit that loads a unit is new or gone: replay it and '
                         'update ADR 0542 and KNOWN')

    def test_no_pillager_shares_a_chapter_with_one(self):
        for stem, x, y in sorted(KNOWN):
            self.assertEqual(pillagers(stem, self.files, self.udefs, self.macros, self.pillage),
                             [], '%s: a pillager can raze the village at (%d,%d) before the '
                             'bot visits it (ADR 0542 assumes none)' % (stem, x, y))

    def test_the_guard_fires_on_a_pillager(self):
        # a chapter whose script loads a Brigand (BrigandAI: AI_B 04) beside a loading visit
        files = {'src/events/chX-eventinfo.h': 'House(0, EventScr_V, 2, 3)',
                 'src/events/chX-eventscript.h': 'LOAD1(0x1, UnitDef_X)'}
        scripts = {'EventScr_V': 'CALL(EventScr_L)', 'EventScr_L': 'LOAD1(0x1, UnitDef_Y)'}
        udefs = 'UnitDef_X[] = {\n    {\n        .ai = {BrigandAI, 0x0, 0x0},\n    },\n};\n'
        self.assertEqual(visit_loads(files, scripts), {('chX', 2, 3)})
        self.assertEqual(pillagers('chX', files, udefs, self.macros, self.pillage),
                         [('UnitDef_X', 0x04)])
        with self.assertRaises(ValueError):
            ai_values('UnknownAI, 0', self.macros)


if __name__ == '__main__':
    unittest.main()
