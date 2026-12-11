"""Guard the public 1.1.4 entrypoints and update feeds against drift."""
import json
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
VERSION, BUILD = '1.1.4', 114
BASE = 'https://github.com/COINLOGY/diakitw/releases/download/v1.1.4/'
# Порядок платформ в manifest.json: две архитектуры Mac, затем Windows, Linux, Android.
KEYS = {'mac-silicon': 'macos-arm64', 'mac-intel': 'macos-x86_64',
        'android': 'android', 'windows': 'windows-x64', 'linux': 'linux-x64'}


class Publication111(unittest.TestCase):
    def test_surfaces_and_feeds_match(self):
        manifest = json.loads((ROOT / 'manifest.json').read_text())
        readme = (ROOT / 'README.md').read_text()
        page = (ROOT / 'index.html').read_text()
        v1 = json.loads((ROOT / 'updates/v1.json').read_text())
        v2 = json.loads((ROOT / 'updates/v2.json').read_text())
        self.assertTrue(manifest['published'])
        self.assertIn(VERSION, manifest['release'])
        self.assertEqual([p['id'] for p in manifest['platforms']], list(KEYS))
        self.assertIn('v1.1.4', readme)
        self.assertIn('v1.1.4', page)
        self.assertIn('1.1.4', (ROOT / 'release/1.1.4.md').read_text())
        # Прежние выпуски сняты с публикации: в лентах остаётся только текущий.
        self.assertEqual([r['version'] for r in v1['releases']], [VERSION])
        self.assertEqual([r['version'] for r in v2['releases']], [VERSION])
        for feed in (v1, v2):
            first = feed['releases'][0]
            self.assertEqual(first['build'], BUILD)
            # Канал в ленте и признак предрелиза в манифесте обязаны совпадать:
            # обычный выпуск идёт в stable, предрелиз — в preview.
            self.assertEqual(first['channel'], 'preview' if manifest['prerelease'] else 'stable')
        self.assertEqual(set(v1['releases'][0]['assets']), set(KEYS.values()) - {'android'})
        self.assertEqual(set(v2['releases'][0]['assets']), {'android'})
        for p in manifest['platforms']:
            pid = p['id']
            self.assertEqual((p['version'], p['displayVersion'], p['build']), (VERSION, VERSION, BUILD))
            self.assertEqual(p['url'], BASE + p['filename'])
            self.assertRegex(p['sha256'], r'^[a-f0-9]{64}$')
            self.assertGreater(p['size_bytes'], 0)
            self.assertTrue(any(f'[{p["filename"]}]({p["url"]})' in line and p['sha256'] in line
                                for line in readme.splitlines()), pid)
            feed = v2 if pid == 'android' else v1
            a = feed['releases'][0]['assets'][KEYS[pid]]
            self.assertEqual((a['url'], a['size'], a['sha256']),
                             (p['url'], p['size_bytes'], p['sha256']), pid)
        combined = readme.lower() + page.lower() + json.dumps(manifest).lower()
        self.assertNotIn('1.1.4-ios-', combined)
        self.assertNotIn('actions/upload-artifact@', (ROOT / '.github/workflows/ios-build-111.yml').read_text())
        self.assertIn('Gatekeeper', readme)
        self.assertIn('SmartScreen', readme)


if __name__ == '__main__':
    unittest.main()
