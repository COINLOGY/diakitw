#!/usr/bin/env python3
"""Гейт поиска устройств через Bonjour.

Проверяет, что в приложении есть независимый от ARP путь: просмотр служб
через Network.framework, защита продолжений от двойного завершения и то, что
скан действительно склеивает находки Bonjour с таблицей ARP.
"""
import pathlib
import sys

root = pathlib.Path(__file__).resolve().parent.parent
browse = (root / "Sources/MacdirCore/LANBrowse.swift").read_text()
scan = (root / "Sources/MacdirCore/LANScan.swift").read_text()
panel = (root / "Sources/macdir/LANPanel.swift").read_text()

# Свой файл, свой импорт: поиск идёт через Network.framework, а не через Process.
assert "import Network" in browse, "Bonjour через Network.framework"
assert "NWBrowser(for: .bonjour(" in browse, "просмотр служб"
assert "includePeerToPeer = true" in browse, "peer-to-peer сети тоже видны"
assert "NWConnection(to: endpoint" in browse, "адрес берётся из разрешения службы"
assert "final class OnceBox" in browse and "lock.unlock()" in browse, "продолжение завершается один раз"

# Набор служб должен покрывать бытовую и офисную технику, а не одну-две.
for service in ['_airplay._tcp.', '_raop._tcp.', '_googlecast._tcp.', '_ipp._tcp.',
                '_smb._tcp.', '_ssh._tcp.', '_homekit._tcp.', '_companion-link._tcp.',
                '_printer._tcp.', '_workstation._tcp.']:
    assert service in browse, service

# Имена приходят с экранированием — их нужно приводить к читаемому виду.
assert 'replacingOccurrences(of: "\\\\032", with: " ")' in browse, "пробелы в именах служб"

# Скан использует Bonjour и сообщает, сколько нашёл именно он.
assert "await LANBrowse.devices(timeout:" in scan, "скан вызывает Bonjour"
assert "public var bonjour: Int" in scan, "в отчёте есть счётчик Bonjour"
assert "Bonjour " in scan, "итог скана сообщает Bonjour"

# Устройства без адреса не должны ломать список и пробу портов.
assert 'ip.isEmpty ? "name:" + (name ?? "") : ip' in scan, "id для устройств без адреса"
assert "for device in snapshot where !device.ip.isEmpty" in scan, "порты только по адресам"
assert 'device.ip.isEmpty ? "—" : device.ip' in panel, "пустой адрес показывается прочерком"
assert "report.bonjour" in panel and "Bonjour " in panel, "счётчик Bonjour виден в панели"

print("Bonjour-поиск: службы, разрешение адресов и склейка с ARP на месте")
sys.exit(0)
