import sys
import tempfile
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from catalog import read_po
from extract_assets import append_missing

class AssetMergeTests(unittest.TestCase):
    def test_append_preserves_original_bytes_flags_and_fallbacks(self):
        with tempfile.TemporaryDirectory() as directory:
            po = Path(directory) / 'ja.po'
            original = b'# translator comment\n#, fuzzy\nmsgctxt "i2:existing"\nmsgid "Existing"\nmsgstr "keep"\n'
            po.write_bytes(original)
            rows = [('i2:existing', 'Existing', 'a:1'), ('text', 'Existing', 'b:2'),
                    ('text', 'SMALLSWORD:', 'b:3'), ('text', 'Missing label', 'b:4'),
                    ('text', 'Missing label', 'b:5')]
            added = append_missing(po, rows, 'ja')
            self.assertTrue(po.read_bytes().startswith(original))
            self.assertEqual(len(added), 2)
            entries = read_po(po)
            self.assertEqual(entries[0].flags, {'fuzzy'})
            self.assertEqual(entries[1].msgstr, 'スモールソード：')
            self.assertEqual(entries[2].msgstr, '')
            self.assertEqual(append_missing(po, rows, 'ja'), [])
