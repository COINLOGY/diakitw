"""Apple build-only candidate identity and honest updater gate."""
from pathlib import Path
import plistlib

r = Path(__file__).resolve().parents[2]
mac = r / 'macdir'
ios = r / 'ios'
for root in (ios, mac):
    info = plistlib.loads((root / 'Info.plist').read_bytes())
    assert (info['CFBundleShortVersionString'], info['CFBundleVersion']) == ('1.1.8', '118')
    checker = root / ('Sources/MacdirCore/UpdateChecker.swift' if root == mac else 'Sources/UpdateChecker.swift')
    source = checker.read_text()
    assert source.count('public static let version = "1.1.8"') == 2
    assert source.count('public static let build = 118') == 2
assert 'public static let version = "1.1.8"' in (mac / 'Sources/MacdirCore/UpdateChecker.swift').read_text()
assert '.applicationVersion: "1.1.8"' in (mac / 'Sources/macdir/main.swift').read_text()
assert 'diakitw 1.1.8 (118)' in (mac / 'Sources/macdir/UpdateMenu.swift').read_text()
assert '1.1.8 · iOS · build 118' in (ios / 'Sources/DiakitwApp.swift').read_text()
assert (ios / 'diakitw.xcodeproj/project.pbxproj').read_text().count('MARKETING_VERSION = 1.1.8;CURRENT_PROJECT_VERSION = 118;') == 2
assert "VERSION = '1.1.8'" in (mac / 'package-diagnostics-dmg.py').read_text()
assert "BUILD = '118'" in (mac / 'package-diagnostics-dmg.py').read_text()
assert "'build': '118'" in (mac / 'Tests/verify_ci_artifacts.py').read_text()
for path in ('ios/Scripts/ci-build.sh', '.github/workflows/ios-build-111.yml'):
    text = (r / path).read_text()
    assert '1.1.8' in text and '0.5.7' not in text, path
assert 'CODE_SIGNING_ALLOWED=NO' in (ios / 'Scripts/ci-build.sh').read_text()
assert 'codesign --force --sign -' not in (mac / 'build.sh').read_text()
assert 'Скачать в браузере' in (mac / 'Sources/macdir/UpdateMenu.swift').read_text()
assert 'Открыть страницу релиза' in (ios / 'Sources/UpdateSection.swift').read_text()
print('PASS unified Apple 1.1.8/118 identity')
