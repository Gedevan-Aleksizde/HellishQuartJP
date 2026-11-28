from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'tools'))
from build_config import load_config


class BuildConfigTests(unittest.TestCase):
    def config(self, text):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'build.yaml'
            path.write_text(text, encoding='utf-8')
            return load_config(path)

    def test_french_paths_and_parameters(self):
        value = self.config('version: "1.2.3"\nlanguage:\n  code: fr\n  name: French\n  aliases: [Français]\n  font: Arial\n')
        self.assertTrue(value['po_file'].replace('\\','/').endswith('/po/fr/fr.po'))
        self.assertEqual(value['package_name'], 'HellishQuartJP-fr')
        self.assertIn('-1.2.3-fr-', value['zip_name'])
        self.assertEqual(value['language']['aliases'], ['Français'])

    def test_norwegian_code_is_not_a_yaml_boolean(self):
        value = self.config('version: "1"\nlanguage: {code: no, name: Norwegian}\n')
        self.assertEqual(value['language']['code'], 'no')

    def test_invalid_config_rejected(self):
        for value in ['version: 1.2\nlanguage: {code: ja, name: Japanese}',
                      'version: "1"\nlanguage: {code: ../ja, name: Japanese}',
                      'version: "1"\nlanguage: {code: ja, name: Japanese, aliases: bad}',
                      'version: "1"\nlanguage: {code: ja, name: Japanese, typo: x}']:
            with self.subTest(value=value), self.assertRaises(ValueError):
                self.config(value)


if __name__ == '__main__':
    unittest.main()
