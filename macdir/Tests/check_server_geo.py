"""Страна и флаг у сервера: правила запроса, кэш и вид строки.

Проверяются исходники (Swift на Linux не соберём) и отдельно — модель правил
на Python, чтобы адреса проверялись не «на глаз».
"""
import re
from pathlib import Path

root = Path(__file__).resolve().parents[1]
geo = (root / 'Sources/MacdirCore/ServerGeo.swift').read_text()
panel = (root / 'Sources/macdir/ServerPanel.swift').read_text()
lookup = (root / 'Sources/macdir/ServerGeoLookup.swift').read_text()

# --- модель + правила -------------------------------------------------------
assert 'public struct ServerGeo: Codable, Equatable' in geo
assert 'public let address: String' in geo and 'public let checkedAt: Double' in geo
assert 'public var label: String?' in geo
assert 'guard let country, !country.isEmpty else { return nil }' in geo, 'без страны подписи нет'
assert 'EgressLocation.validCountryCode(countryCode)' in geo, 'флаг только из проверенного ISO-кода'
assert "unicodeScalars" in geo and '127397' in geo, 'флаг строится из ISO-кода, а не из названия'

assert 'public enum ServerGeoRules' in geo
assert 'public static let ttl: Double = 86_400' in geo, 'кэш на сутки'
assert 'public static let maxBytes = 16_384' in geo, 'ответ ограничен по размеру'

# приватные диапазоны должны быть перечислены явно
for needle in ('a == 0 || a == 10 || a == 127',
               'a == 172 && (16...31).contains(b)',
               'a == 192 && b == 168',
               'a == 169 && b == 254',
               'a >= 224'):
    assert needle in geo, needle
for needle in ('host == "::" || host == "::1"', '"fe80", "fc", "fd", "ff"'):
    assert needle in geo, needle

# ответ обязан относиться к тому адресу, который спросили
assert 'guard echoed.lowercased() == asked else { return nil }' in geo, 'эхо-адрес сверяется'
assert 'MacIdentity.validAddress(echoed)' in geo, 'адрес из ответа валидируется'

assert 'public static func isFresh(_ geo: ServerGeo, now: Double) -> Bool' in geo
assert 'components.host = "get.geojs.io"' in geo and '"/v1/ip/geo/"' in geo

# --- кэш на диске -----------------------------------------------------------
assert 'public struct ServerGeoStore' in geo
assert 'Library/Application Support/macdir/geo' in geo
assert 'attributes: [.posixPermissions: 0o700]' in geo
assert '[.posixPermissions: 0o600]' in geo, 'файл только для владельца'
assert 'FileManager.default.replaceItemAt' in geo, 'атомарная замена'
assert 'public static let maxBytes = 262_144' in geo
assert 'public func prune(keeping ids: Set<String>)' in geo, 'удалённые серверы вычищаются'

# --- сетевой запрос ---------------------------------------------------------
assert 'final class ServerGeoLookup' in lookup
assert 'URLSessionConfiguration.ephemeral' in lookup
assert 'timeoutIntervalForRequest = 8' in lookup and 'timeoutIntervalForResource = 8' in lookup
assert 'httpCookieStorage = nil' in lookup and 'urlCredentialStorage = nil' in lookup
assert 'completionHandler(nil)' in lookup, 'редиректы не выполняются'
assert 'data.count < ServerGeoRules.maxBytes' in lookup, 'тело ограничено при чтении'
assert 'ServerGeoRules.decode(data, status: 200, address: address' in lookup, 'разбор только через правила'
assert 'guard let geo, geo.address == address else { return }' in panel, 'ответ принимается только для того же адреса'

# --- панель -----------------------------------------------------------------
assert '@Published var serverGeo: [String: ServerGeo] = [:]' in panel
assert 'private let geoStore = ServerGeoStore()' in panel
assert 'private func restoreGeo() { serverGeo = geoStore.load() }' in panel
assert 'private func geoAddress(_ config: ServerConfig) -> String' in panel
assert 'guard config.country == nil, ServerGeoRules.isLookupAllowed(address) else { continue }' in panel, 'приватные адреса не запрашиваются'
assert 'ServerGeoRules.isFresh(cached, now: now)' in panel, 'кэш не запрашивается повторно'
assert 'geoStore.prune(keeping: Set(value.configs.map { $0.id }))' in panel
assert 'guard let label = geo?.label else { return base }' in panel, 'страна выводится после адреса'
assert 'return base + " " + label' in panel
# Функция объявлена один раз; показывается в строке списка, в карточке парка
# (каждый вид карточки) и в панели сервера — поэтому мест стало больше трёх.
assert panel.count('private func addressWithCountry(') == 1, 'функция адреса объявлена один раз'
assert panel.count('addressWithCountry(') >= 4, 'функция и места показа'
for place in ['addressWithCountry(config.headerAddress + ":"',
              'addressWithCountry(config.headerAddress, geo)',
              'addressWithCountry(config.target + ":"']:
    assert place in panel, 'место показа страны: ' + place
# найденная страна не должна подменяться на догадку при отсутствии данных
assert '?? "страна неизвестна"' not in panel

# --- модель правил: те же адреса на Python ----------------------------------
def allowed(host: str) -> bool:
    host = host.strip().lower()
    if not host or len(host.encode()) > 253:
        return False
    if not re.fullmatch(r'[a-z0-9.:-]+', host):
        return False
    if ':' in host:
        if host in ('::', '::1') or host.startswith(('fe80', 'fc', 'fd', 'ff')):
            return False
        return True
    parts = host.split('.')
    if len(parts) == 4 and all(p.isdigit() for p in parts):
        a, b = int(parts[0]), int(parts[1])
        if not all(0 <= int(p) <= 255 for p in parts):
            return False
        if a in (0, 10, 127) or (a == 172 and 16 <= b <= 31) or (a == 192 and b == 168) \
                or (a == 169 and b == 254) or a >= 224:
            return False
        return True
    return '.' in host and any(c.isalpha() for c in host)


cases = {
    '88.214.54.180': True, '177.202.114.197': True, '1.1.1.1': True, '172.32.0.1': True,
    '10.0.0.5': False, '127.0.0.1': False, '192.168.1.1': False, '172.20.0.1': False,
    '169.254.1.1': False, '224.0.0.1': False, '::1': False, 'fe80::1': False,
    'fd00::1': False, 'example.com': True, 'root@1.2.3.4': False, '': False,
}
for host, expected in cases.items():
    got = allowed(host)
    assert got is expected, f'{host}: ожидалось {expected}, получено {got}'


# --- ручная страна в записи сервера ----------------------------------------
config = (root / 'Sources/MacdirCore/ServerSampler.swift').read_text()
store = (root / 'Sources/MacdirCore/ServerConfigStore.swift').read_text()
assert 'public let country: String?' in config, 'поле страны в записи'
assert 'case id, name, target, identityFile, role, domain, ipAddress, country,' in config
assert 'country = try c.decodeIfPresent(String.self, forKey: .country)' in config
assert '"ipAddress", "country", "authentication"' in store, 'правка сервера не должна терять страну'

assert 'public static func manual(address: String, countryCode: String) -> ServerGeo?' in geo
assert 'EgressLocation.validCountryCode(countryCode)' in geo
assert 'Locale(identifier: "ru_RU").localizedString(forRegionCode: code)' in geo, 'название страны по-русски'

assert 'func displayGeo(_ config: ServerConfig) -> ServerGeo?' in panel, 'ручная страна перекрывает ответ'
assert 'if let code = config.country, let manual = ServerGeo.manual' in panel
assert 'guard config.country == nil, ServerGeoRules.isLookupAllowed(address) else { continue }' in panel, 'при ручной стране сервис не спрашивают'
assert '@Published var draftCountry = ""' in panel
assert 'TextField("Страна вручную, ISO (необязательно, например DE)", text: $model.draftCountry)' in panel
assert panel.count('model.displayGeo(config)') == 3, 'список, подробная панель и строка парка'

print('Server country and flag: правила, кэш, разбор и вид строки проверены')
