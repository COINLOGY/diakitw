"""Раздел «Устройства в сети»: связка сканера, раздела и разрешения macOS.

Проверяется исходник и plist, а не живая сеть: сам скан выполняется на Mac.
"""
from pathlib import Path

root = Path(__file__).resolve().parents[1]
scan = (root / 'Sources/MacdirCore/LANScan.swift').read_text()
panel = (root / 'Sources/macdir/LANPanel.swift').read_text()
shell = (root / 'Sources/macdir/ServerPanel.swift').read_text()
plist = (root / 'Info.plist').read_text()

# --- движок: без root, без сервера, только локальная сеть ---
for part in ['public static func interfaces()', 'public static func hosts(in interface: LANInterface)',
             'public static func poke(', 'public static func arpTable()', 'public static func names(',
             'public static func portOpen(', 'public static func scan(interface name: String?']:
    assert part in scan, part
assert 'getifaddrs(' in scan and 'inet_pton(' in scan, 'адреса берутся из системных вызовов'
assert 'sendto(' in scan, 'присутствие определяется UDP-опросом до ARP'
assert '"/usr/sbin/arp"' in scan and '["-an"]' in scan, 'ARP читается системной утилитой'
assert 'INCOMPLETE' in scan, 'неполные записи ARP отбрасываются'
assert 'maxHosts = 1024' in scan and 'min(32, max(16, interface.prefix))' in scan, 'граница подсети'
assert 'URLSession' not in scan and 'http://' not in scan and 'https://' not in scan, 'скан не ходит в интернет'
assert 'sudo' not in scan and 'Authorization' not in scan, 'скан не требует root'

# --- интерфейс раздела ---
assert 'final class LANModel' in panel and '@MainActor' in panel
assert 'LANScan.scan(interface: name)' in panel
assert 'Устройства в сети' in panel
assert 'Сканировать' in panel and 'Автообновление' in panel
assert '"lan.autoRefresh"' in panel, 'режим автообновления сохраняется'
assert 'Показывается то, что видно с этого Mac' in panel, 'оговорка о границах скана'

# --- подключение к окну и разрешение macOS ---
assert 'Text("Устройства в сети").tag(2)' in shell
assert 'else if servers.section == 2 { LANPanel()' in shell
assert 'NSLocalNetworkUsageDescription' in plist
assert 'локальной сети' in plist
print('раздел «Устройства в сети»: связка, границы и разрешение на месте')
