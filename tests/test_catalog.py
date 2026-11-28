import base64
import csv
import gettext
import io
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from catalog import Entry, HEADER, compile_mo, merge_dump, read_po, write_po


class CatalogTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def test_gnu_gettext_contexts_and_multiline_roundtrip(self):
        entries = [Entry(msgstr=HEADER), Entry("menu", "Open", "開く"),
                   Entry("status", "Open", "開放"), Entry("text", 'a\n"b"\\c', "一行目\n二行目"),
                   Entry("text", "Pending", "仮訳", {"fuzzy"}), Entry("text", "Old", "旧訳", obsolete=True)]
        po, mo = self.directory / "ja.po", self.directory / "ja.mo"
        write_po(entries, po)
        self.assertEqual(compile_mo(read_po(po), mo), 3)
        catalog = gettext.GNUTranslations(io.BytesIO(mo.read_bytes()))
        self.assertEqual(catalog.pgettext("menu", "Open"), "開く")
        self.assertEqual(catalog.pgettext("status", "Open"), "開放")
        self.assertEqual(catalog.pgettext("text", 'a\n"b"\\c'), "一行目\n二行目")
        self.assertEqual(catalog.pgettext("text", "Pending"), "Pending")
        self.assertEqual(catalog.pgettext("text", "Old"), "Old")

        original_po = po.read_bytes()
        self.assertEqual(compile_mo(read_po(po), mo, include_fuzzy=True), 4)
        catalog = gettext.GNUTranslations(io.BytesIO(mo.read_bytes()))
        self.assertEqual(catalog.pgettext("text", "Pending"), "仮訳")
        self.assertEqual(catalog.pgettext("text", "Old"), "Old")
        self.assertEqual(po.read_bytes(), original_po)

    def test_changed_game_english_requires_review(self):
        dump = self.directory / "dump.tsv"
        with dump.open("w", newline="", encoding="utf-8") as stream:
            writer = csv.writer(stream, delimiter="\t")
            writer.writerow(["context", "english", "japanese", "description"])
            writer.writerow([base64.b64encode(s.encode()).decode() for s in ["i2:save", "Save game", "ゲームを保存", ""]])
        old = [Entry("i2:save", "Save", "保存する")]
        entry = merge_dump(dump, old, {})[1]
        self.assertEqual(entry.msgid, "Save game")
        self.assertEqual(entry.msgstr, "保存する")
        self.assertIn("fuzzy", entry.flags)

    def test_format_parameters_are_not_silently_lost(self):
        with self.assertRaises(ValueError):
            compile_mo([Entry("text", "Score: {0}", "得点")], self.directory / "bad.mo")
        compile_mo([Entry("text", "{0} / {1}", "{1} と {0}")], self.directory / "good.mo")
        with self.assertRaises(ValueError):
            compile_mo([Entry("text", "Score: {0}", "得点", {"fuzzy"})],
                       self.directory / "bad-fuzzy.mo", include_fuzzy=True)

    def test_later_game_exports_keep_hardcoded_ui_translations(self):
        dump = self.directory / "empty.tsv"
        dump.write_text("context\tenglish\tjapanese\tdescription\n", encoding="utf-8")
        entries = merge_dump(dump, [Entry("text", "Direct UI", "直接表示")], {})
        self.assertEqual(entries[1].msgstr, "直接表示")
        self.assertFalse(entries[1].obsolete)

    def test_duplicate_po_entries_rejected(self):
        path = self.directory / "bad.po"
        write_po([Entry("text", "Open", "開く"), Entry("text", "Open", "開放")], path)
        with self.assertRaises(ValueError):
            read_po(path)


if __name__ == "__main__":
    unittest.main()
