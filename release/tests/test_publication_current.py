#!/usr/bin/env python3
"""Единая проверка публикации текущего выпуска.

Заменяет легаси-проверки 1.0.x/1.1.x-кандидатов, которые держали старые версии и
краснили job всегда. Проверяет то, что реально публикуется: манифест, обе ленты,
README и страницу — и требует, чтобы имена, размеры и SHA-256 в них совпадали
между собой и соответствовали текущей версии.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
VERSION = '1.1.4'
BUILD = 114
BASE = f'https://github.com/COINLOGY/diakitw/releases/download/v{VERSION}/'

manifest = json.loads((ROOT / 'manifest.json').read_text())
feed_mac = json.loads((ROOT / 'updates/v1.json').read_text())
feed_android = json.loads((ROOT / 'updates/v2.json').read_text())
readme = (ROOT / 'README.md').read_text()
index = (ROOT / 'index.html').read_text()

# Манифест: версия, сборка и признак релиза.
assert manifest['release'].startswith(VERSION), manifest['release']
assert manifest['prerelease'] is False, 'публикуемый выпуск не должен быть предрелизом'
assert str(manifest['distribution_revision']) == str(BUILD), manifest['distribution_revision']
assert VERSION in manifest['changes'], 'примечания манифеста описывают не этот выпуск'
assert '1.1.3' not in manifest['changes'], 'в примечаниях осталась прошлая версия'

surfaces = {}
for platform in manifest['platforms']:
    assert platform['version'] == VERSION and platform['build'] == BUILD, platform['id']
    assert platform['filename'].endswith(('.dmg', '.apk', '.zip', '.tar.gz')), platform['id']
    assert platform['size_bytes'] > 0 and re.fullmatch(r'[0-9a-f]{64}', platform['sha256']), platform['id']
    assert platform['url'] == BASE + platform['filename'], platform['url']
    surfaces[platform['id']] = (platform['filename'], platform['size_bytes'], platform['sha256'])

# Ленты: stable-канал, та же версия и те же байты.
for feed, name in ((feed_mac, 'updates/v1.json'), (feed_android, 'updates/v2.json')):
    release = feed['releases'][0]
    assert release['version'] == VERSION and release['build'] == BUILD, name
    assert release['channel'] == 'stable', name + ': канал должен быть stable'
    assert VERSION in release['notes'], name + ': примечания не про этот выпуск'
    for asset, info in release['assets'].items():
        key = {'macos-arm64': 'mac-silicon', 'macos-x86_64': 'mac-intel',
               'windows-x64': 'windows', 'linux-x64': 'linux', 'android': 'android'}[asset]
        assert (info['url'], info['size'], info['sha256']) == (BASE + surfaces[key][0],
                                                               surfaces[key][1], surfaces[key][2]), (name, asset)

# README: каждая строка загрузки несёт тот же файл, размер и хеш.
listed = re.findall(r'- \[(diakitw-[^\]]+)\]\(([^)]+)\) — (\d+) байт; SHA-256 `([0-9a-f]{64})`', readme)
assert len(listed) >= 5, 'в README меньше пяти файлов выпуска'
by_name = {name: (url, int(size), digest) for name, url, size, digest in listed}
for key, (filename, size, digest) in surfaces.items():
    assert filename in by_name, filename
    url, listed_size, listed_digest = by_name[filename]
    assert (url, listed_size, listed_digest) == (BASE + filename, size, digest), filename

# Страница и README не должны рекламировать прошлую версию.
for surface_name, text in (('README.md', readme), ('index.html', index)):
    assert '1.1.3' not in text, surface_name + ': осталась прошлая версия'
    assert VERSION in text, surface_name + ': нет текущей версии'

print(f'публикация {VERSION} ({BUILD}): манифест, ленты, README и страница совпадают')
sys.exit(0)
