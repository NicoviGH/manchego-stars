#!/usr/bin/env python3
"""The wiki is the Fire Emblem Wiki's chapter page, cloned and filled from the chapter YAML and
the decomp (#487). These pin that it builds from the real repo, that every chapter gets its page
and its subpages, that open decisions stay off it, and that the numbers it prints are the ones the game produces."""
import collections
import os
import re
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import difficulty                                      # noqa: E402
import gen_wiki                                        # noqa: E402
import unit_load                                       # noqa: E402


def section(page, pid):
    return re.search(r'<section class="page" id="%s".*?</section>' % re.escape(pid), page,
                     re.S).group(0)


class TestGenWiki(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        out, cls.n = gen_wiki.build()
        with open(out, encoding='utf-8') as f:
            cls.page = f.read()
        cls.chapters = gen_wiki.chapters()

    def test_every_chapter_has_a_page_and_design_notes(self):
        for c in self.chapters:
            self.assertIn('<section class="page" id="%s"' % c['_slug'], self.page)
            self.assertIn('<section class="page" id="%s/design"' % c['_slug'], self.page)
        self.assertEqual(self.n, len(self.chapters))

    def test_sections_follow_the_wiki_s_order_and_nothing_else(self):
        # Plot, Chapter data (Character, Item, Shop, Enemy + Reinforcements, Boss), Strategy:
        # the cloned page carries only the original's sections, in its order.
        order = ['Plot', 'Chapter_data', 'Character_data', 'Item_data', 'Shop_data',
                 'Enemy_data', 'Reinforcements', 'Boss_data', 'Strategy']
        for c in self.chapters:
            got = re.findall(r'class="mw-headline" id="%s-([A-Za-z_]+)"' % c['_slug'],
                             section(self.page, c['_slug']))
            self.assertEqual(got, [x for x in order if x in got], c['_slug'])
            self.assertTrue(set(got) <= set(order), c['_slug'])

    def test_the_home_page_is_the_game_article(self):
        # The Fire Emblem Wiki's game page: Plot by act (each chapter names its `act:`),
        # Gameplay, Chapters, Characters; every chapter's story lands under its act.
        home = section(self.page, 'home')
        got = re.findall(r'class="mw-headline" id="home-([A-Za-z_]+)"', home)
        self.assertEqual([g for g in got if not g.startswith('Act_') and g in
                          ('Plot', 'Gameplay', 'Chapters', 'Characters')],
                         ['Plot', 'Gameplay', 'Chapters', 'Characters'])
        for c in self.chapters:
            self.assertTrue(c.get('act'), c['_slug'])

    def test_the_box_art_banner_and_wordmark_are_embedded(self):
        # The home infobox shows the box art, captioned, as the wiki's game page does; the logo
        # slot holds the gold wordmark in its embedded font; the banner sits behind the page,
        # embedded as stored (one JPEG pass).
        import base64
        home = section(self.page, 'home')
        self.assertRegex(home, r'(?s)<table class="infobox">.*?<img alt="Box art" '
                               r'src="data:image/jpeg;base64,.*?Box art\.</span>')
        self.assertIn('<a class="ms-logo" href="#home" title="Visit the main page">Manchego '
                      'Stars <span>Wiki</span></a>', self.page)
        self.assertIn("@font-face{font-family:'MS Logo';src:url(data:font/ttf;base64,", self.page)
        # The header bar keeps the Fire Emblem Wiki's name as a link out to it, and its search.
        self.assertRegex(self.page, r'<div id="p-logo-text" class="mw-portlet"><a [^>]*href='
                                    r'"https://fireemblemwiki.org/"[^>]*>Fire Emblem Wiki</a>')
        self.assertRegex(self.page, r'<div class="mw-portlet" id="p-search">.*?<input '
                                    r'type="search"[^>]*id="searchInput" />')
        self.assertIn("document.getElementById('searchform').addEventListener('submit'",
                      self.page)
        # Every page ends on the navbox, which names every page: search reads a page without it.
        self.assertIn("n=p.querySelector('table.navbox')", self.page)
        # The search button's magnifier is a vendored-style icon, inlined like the others.
        self.assertRegex(self.page, r'#searchButton,#mw-searchButton\{[^}]*background-image:'
                                    r'url\(data:image/svg\+xml;base64,')
        with open(gen_wiki.BANNER, 'rb') as f:
            stored = base64.b64encode(f.read()).decode()
        self.assertIn('body::before{', self.page)
        self.assertIn('url(data:image/jpeg;base64,%s)' % stored, self.page)

    def test_every_page_ends_on_the_game_navbox(self):
        # Template:Nav8's shape, at the foot of every page (#493).
        pages = re.findall(r'<section class="page".*?</section>', self.page, re.S)
        self.assertTrue(pages)
        for p in pages:
            self.assertIn('mw-collapsed navbox', p, p[:80])

    def test_lord_select_lists_ch01s_candidates(self):
        import inject.cast
        lord = section(self.page, 'lord-select')
        for uid, *_ in inject.cast._classed_cast(gen_wiki.CAMPAIGN, available_at=1)[0]:
            self.assertIn(gen_wiki.load_yaml(os.path.join(
                gen_wiki.CAMP, 'pcs', uid + '.yaml')).get('lord_pitch'), lord.replace('&#39;', "'"))

    def test_a_faceless_pid_shows_its_class_card(self):
        # GetUnitPortraitId: the grell's raw pid has no portrait, so the ROM shows the Mogall's.
        chap = next(c for c in self.chapters if c['_slug'] == 'ch03')
        grell = next(e for e in chap['enemy_units'] if e['id'] == 'grell')
        self.assertEqual(gen_wiki.rom_portrait(chap, grell).size, (80, 72))

    def test_book_characters_cite_the_book_in_trivia(self):
        for stem in ('hlin-trollbane', 'scramsax', 'sephek-kaltro', 'duvessa-shane',
                     'vellynne-harpell', 'trex', 'izobai', 'ravisin', 'dorbulgruf', 'messie',
                     'sahnar', 'basil', 'grell'):
            self.assertRegex(gen_wiki.lore_book(stem) or '', r"Rime of the Frostmaiden'' \(pp?\. ",
                             stem)

    def test_open_decisions_stay_off_the_wiki(self):
        # They live in each chapter's `open_questions` and on #486 (Nicolas, 2026-10-14).
        self.assertNotIn('id="decisions"', self.page)
        self.assertNotIn('Open questions', self.page)

    def test_twin_payload_is_read_from_the_decomp(self):
        # vanilla Ch5's village/clear gifts all reach ch05 (ADR 0049's 1:1 economy)
        ch05 = section(self.page, 'ch05/design')
        self.assertIn('ITEM_GUIDINGRING', ch05)
        self.assertNotIn('not found in Manchego Stars</span>', ch05)

    def test_item_names_are_the_games_own(self):
        self.assertEqual(gen_wiki.item_name('ITEM_BOOSTER_POW'), 'Energy Ring')
        self.assertEqual(gen_wiki.our_item('iron-blade')[1], 'ITEM_BLADE_IRON')
        # FE8 keeps one name per item id: a campaign rename is what the ROM shows
        self.assertEqual(gen_wiki.rom_item_name('ITEM_VULNERARY'), 'Goodberry')


@unittest.skipUnless(__import__('shutil').which('node'), 'node runs the page script')
class TestSearch(unittest.TestCase):
    """The header search's ranking, run as the page runs it: an id or title, then a title that
    holds the words, then a page's own text (its navbox already left out by the caller)."""

    def hit(self, q):
        import json
        import subprocess
        fn = re.search(r'^ (function searchHit\(items,q\)\{.*\})$', gen_wiki.JS, re.M).group(1)
        items = [{'id': 'home', 'title': 'Manchego Stars', 'text': 'Auril and the moose'},
                 {'id': 'ch04', 'title': 'The White Moose', 'text': 'A moose hunt'},
                 {'id': 'unit-hlin', 'title': 'Hlin Trollbane', 'text': 'Auril\'s rime'}]
        out = subprocess.run(['node', '-e', '%s;var h=searchHit(%s,%s);console.log(h?h.id:"")'
                              % (fn, json.dumps(items), json.dumps(q))],
                             capture_output=True, text=True, check=True).stdout.strip()
        return out or None

    def test_an_id_or_title_opens_its_page(self):
        self.assertEqual(self.hit('ch04'), 'ch04')
        self.assertEqual(self.hit('  the white moose '), 'ch04')

    def test_a_title_holding_the_words_outranks_text(self):
        self.assertEqual(self.hit('moose'), 'ch04')     # home's text mentions it first
        self.assertEqual(self.hit('trollbane'), 'unit-hlin')

    def test_else_the_first_page_whose_text_mentions_it(self):
        self.assertEqual(self.hit('auril'), 'home')
        self.assertEqual(self.hit('rime'), 'unit-hlin')
        self.assertIsNone(self.hit('frost giant'))
        self.assertIsNone(self.hit('   '))


class TestEnemySlots(unittest.TestCase):
    def test_the_prologue_boss_reads_the_slot_he_rides(self):
        # The prologue's injector rewrites O'Neill's slot for Sephek (a Myrmidon, Sword C from
        # Joshua), and that slot counts only once the tree holds the rewrite, even though ch00
        # is in CHAPTER_ENEMY_PIDS. Reading no slot printed the bare class's Sword D (#493).
        chap = next(c for c in gen_wiki.chapters() if c.get('is_prologue'))
        boss = next(e for e in chap['enemy_units'] if e.get('id') == 'sephek-kaltro')
        token = gen_wiki.enemy_token(chap, boss)
        oneill = gen_wiki.rom_block('src/data_characters.c', 'CHARACTER_ONEILL')
        if 'CLASS_MYRMIDON' not in oneill:  # an uninjected tree: vanilla O'Neill stands there
            self.assertIsNone(token)
            return
        self.assertEqual(token, 'CHARACTER_ONEILL')
        ranks = gen_wiki._ranks(gen_wiki.class_enum_of(boss['class']), token)
        self.assertEqual(gen_wiki._letter(ranks.get('ITYPE_SWORD')), 'C')
        self.assertNotIn('ITYPE_AXE', ranks)


class TestStrategyNames(unittest.TestCase):
    def test_strategies_name_items_as_the_rom_does(self):
        # FE8 keeps one name per item id; where the campaign renames one (campaign.yaml
        # item_names), the vanilla name never appears in game, so prose must not use it either.
        renamed = gen_wiki.campaign_yaml().get('item_names') or {}
        vanilla = {gen_wiki.item_name(e): new for e, new in renamed.items()}
        for c in gen_wiki.chapters():
            for old, new in vanilla.items():
                self.assertNotIn(old, c.get('strategy') or '', '%s: says %r, the game says %r'
                                 % (c['_slug'], old, new))


class TestPayloadCounts(unittest.TestCase):
    def test_a_twin_item_given_twice_needs_two_of_ours(self):
        got = gen_wiki.payload_verdicts(['ITEM_ELIXIR', 'ITEM_ELIXIR', 'ITEM_TORCH'],
                                        collections.Counter({'ITEM_ELIXIR': 1}),
                                        {'ITEM_TORCH': 'kept for ch09'})
        self.assertEqual(got, ['delivered', 'missing', 'deviation'])

    def test_a_gift_to_a_named_unit_is_one_row(self):
        # Vanilla Ch6 gives the Orion's Bolt to Eirika: one item, listed once with its
        # recipient. Listing the gift and the grant apart asked ch06 for a second Bolt (#493).
        chap = next(c for c in gen_wiki.chapters() if c['_slug'] == 'ch06')
        html = gen_wiki.twin_payload_html(chap, 'FE8 Ch6')
        self.assertEqual(html.count('<code>ITEM_ORIONSBOLT</code>'), 1)
        self.assertIn('Given to Eirika', html)
        hidden = gen_wiki.twin_payload_html(chap, 'FE8 Ch15')
        self.assertEqual(hidden.count('Hidden treasure'), 9)


class TestGenericNames(unittest.TestCase):
    """A generic's name cell is what the ROM's hover box and unit window print: its pid's
    nameTextId, a faction name (the wiki's own The Protected lists `|name=Cutthroat`), never
    its class (#493). A chapter names its own (`generic_name:`); ch04 keeps vanilla's Monster."""

    @classmethod
    def setUpClass(cls):
        cls.by_slug = {c['_slug']: c for c in gen_wiki.chapters()}

    def generic(self, slug, cls_token):
        chap = self.by_slug[slug]
        ed = next(e for e in gen_wiki.enemy_list(chap) if e.get('class') == cls_token
                  and not (e.get('is_boss') or e.get('is_miniboss')))
        return gen_wiki.rom_unit_name(chap, ed)

    def test_a_generic_reads_its_chapter_s_name_not_its_class(self):
        self.assertEqual(self.generic('ch00', 'soldier'), 'Mercenary')
        self.assertEqual(self.generic('ch01', 'fighter'), 'Goblin')
        self.assertEqual(self.generic('ch02', 'brigand'), 'Raider')
        self.assertEqual(self.generic('ch03', 'archer'), 'Kobold')
        self.assertEqual(self.generic('ch04', 'revenant'), 'Monster')
        self.assertEqual(self.generic('ch05', 'fighter'), 'Risen')
        self.assertEqual(self.generic('ch06', 'cavalier'), 'Merfolk')
        self.assertEqual(self.generic('ch07', 'mage'), 'Militia')

    def test_a_generic_never_reads_a_stat_donor_s_name(self):
        # enemy_token's stat-donor fallback names a vanilla character; a generic never takes it,
        # in a chapter with a pid table or without one
        uid = next(iter(gen_wiki.inject.stats.BASE_DONOR))
        self.assertEqual('Goblin', gen_wiki.rom_unit_name(self.by_slug['ch01'],
                                                          {'id': uid, 'class': 'fighter'}))
        self.assertEqual('', gen_wiki.rom_unit_name({'_slug': 'ch99'}, {'id': uid}))

    def test_a_generic_s_stats_read_the_row_it_clones(self):
        # with no build tree the chapter's own pid is vanilla's "Enemy" stub (a Brigand)
        chap = self.by_slug['ch01']
        ed = next(e for e in gen_wiki.enemy_list(chap) if e.get('class') == 'fighter')
        self.assertEqual('0x80', gen_wiki.enemy_token(chap, ed))

    def test_the_enemy_row_prints_it(self):
        chap = self.by_slug['ch02']
        ed = next(e for e in gen_wiki.enemy_list(chap) if e.get('class') == 'brigand')
        token, lv, inv, n = next(iter(gen_wiki.bodies(ed)))
        row = gen_wiki.wiki_unit_row(chap, ed, token, lv, inv, n, gen_wiki.chapter_shifts(chap),
                                     'normal', gen_wiki.WikiFiles())
        self.assertEqual((row['name'], row['class']), ('Raider', 'Brigand'))


class TestUnitLoad(unittest.TestCase):
    """unit_load against the Fire Emblem Wiki's own Distant Blade tables (FE8 Ch9, Eirika),
    which print what the game loads in each mode."""

    def stats(self, mode, cls, level, **kw):
        got = unit_load.load(cls, level, shifts=difficulty.vanilla_chapter_shifts('FE8 Ch9'),
                             mode=mode, **kw)
        return [unit_load.show(got[s]) for s in unit_load.STATS]

    def test_a_generic_mercenary_matches_the_wiki_in_every_mode(self):
        self.assertEqual(self.stats('tutorial', 'CLASS_MERCENARY', 9),
                         ['20~22', '5~6', '9~10', '9~10', '1~2', '4~5', '0~1', '9', '5'])
        self.assertEqual(self.stats('normal', 'CLASS_MERCENARY', 9),
                         ['22~24', '6~7', '10~11', '9~11', '1~3', '4~6', '1~2', '9', '5'])
        # The wiki prints Luck 2~5 on Difficult; NextRN_N(k) is 0..k-1 (rng.c), so the
        # engine's ceiling is 4. Every other cell agrees.
        self.assertEqual(self.stats('difficult', 'CLASS_MERCENARY', 9),
                         ['25~29', '7~10', '11~14', '10~13', '2~4', '5~7', '1~3', '9', '5'])

    def test_an_unflagged_boss_loads_flat_and_takes_only_the_difficult_bonus(self):
        binks = dict(personal=difficulty.vanilla_personal_line('CHARACTER_BINKS'),
                     autolevel=False, base_level=5)
        flat = ['42', '16', '10', '8', '3', '12', '8', '13', '6']
        self.assertEqual(self.stats('tutorial', 'CLASS_WARRIOR', 5, **binks), flat)
        self.assertEqual(self.stats('normal', 'CLASS_WARRIOR', 5, **binks), flat)
        self.assertEqual(self.stats('difficult', 'CLASS_WARRIOR', 5, **binks),
                         ['44~45', '17~18', '10~11', '8~9', '3~4', '12~13', '8~9', '13', '6'])

    def test_a_promoted_generic_takes_the_promotion_bonus(self):
        # UnitAutolevel: +9 levels of class growths on Normal, +19 on Difficult (#490)
        plain = unit_load.load('CLASS_SNIPER', 1, mode='normal')
        self.assertGreater(plain['HP'][0], unit_load.class_line('CLASS_SNIPER')[0]['HP'])


if __name__ == '__main__':
    unittest.main()
