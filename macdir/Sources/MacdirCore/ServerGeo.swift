import Foundation

/// Страна сервера по его адресу. Данные приходят из того же геосервиса, что и
/// страна выхода, и кэшируются на сутки: адрес меняется редко, а запрос сетевой.
public struct ServerGeo: Codable, Equatable {
 public let address: String
 public let country: String?
 public let countryCode: String?
 public let checkedAt: Double

 public init(address: String, country: String?, countryCode: String?, checkedAt: Double) {
  self.address = address
  self.country = country
  self.countryCode = countryCode
  self.checkedAt = checkedAt
 }

 /// Флаг строится только из проверенного ISO-кода того же ответа, и только
 /// если страна названа: без страны флаг был бы догадкой.
 public var flag: String? {
  guard country != nil, let code = EgressLocation.validCountryCode(countryCode),
        let first = code.unicodeScalars.first, let second = code.unicodeScalars.dropFirst().first,
        let a = Unicode.Scalar(127397 + first.value), let b = Unicode.Scalar(127397 + second.value) else { return nil }
  return "\(String(a))\(String(b))"
 }

 /// Страна, выбранная владельцем вручную: показывается вместо ответа сервиса,
 /// поэтому провайдер не может «переселить» сервер в другую страну.
 public static func manual(address: String, countryCode: String) -> ServerGeo? {
  guard let code = EgressLocation.validCountryCode(countryCode) else { return nil }
  let name = Locale(identifier: "ru_RU").localizedString(forRegionCode: code) ?? code
  return ServerGeo(address: address, country: name, countryCode: code, checkedAt: 0)
 }

 /// «🇸🇪 Швеция». nil — страна неизвестна, и тогда в строке ничего не пишется
 /// вместо выдуманной страны.
 public var label: String? {
  guard let country, !country.isEmpty else { return nil }
  return [flag, country].compactMap { $0 }.joined(separator: " ")
 }
}

/// Правила обращения к внешнему геосервису и разбора его ответа.
public enum ServerGeoRules {
 /// Адрес меняется редко: сутки — компромисс между свежестью и лишними запросами.
 public static let ttl: Double = 86_400
 public static let maxBytes = 16_384
 public static let maxHostLength = 253

 /// Приватные, служебные и локальные адреса не запрашиваем: внешний сервис
 /// про них всё равно ничего осмысленного не скажет, а запрос утечёт наружу.
 public static func isLookupAllowed(_ address: String) -> Bool {
  let host = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  guard !host.isEmpty, host.utf8.count <= maxHostLength else { return false }
  let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789.-:")
  guard host.unicodeScalars.allSatisfy({ allowed.contains(Character($0)) }) else { return false }
  if host.contains(":") { return isPublicIPv6(host) }
  let octets = host.split(separator: ".").map { Int($0) }
  if octets.count == 4, octets.allSatisfy({ $0 != nil }) {
   return isPublicIPv4(octets.compactMap { $0 })
  }
  // Имя узла: буквы есть, значит это DNS-имя, а не литерал.
  return host.contains(".") && host.contains(where: { $0.isLetter })
 }

 public static func isPublicIPv4(_ parts: [Int]) -> Bool {
  guard parts.count == 4, parts.allSatisfy({ (0...255).contains($0) }) else { return false }
  let (a, b) = (parts[0], parts[1])
  if a == 0 || a == 10 || a == 127 { return false }
  if a == 172 && (16...31).contains(b) { return false }
  if a == 192 && b == 168 { return false }
  if a == 169 && b == 254 { return false }
  if a >= 224 { return false }
  return true
 }

 public static func isPublicIPv6(_ host: String) -> Bool {
  if host == "::" || host == "::1" { return false }
  for prefix in ["fe80", "fc", "fd", "ff"] where host.hasPrefix(prefix) { return false }
  // IPv4, записанный в IPv6 (::ffff:10.0.0.1), проверяем по хвосту.
  if let tail = host.split(separator: ":").last, tail.contains(".") {
   let octets = tail.split(separator: ".").map { Int($0) }
   if octets.count == 4, octets.allSatisfy({ $0 != nil }) { return isPublicIPv4(octets.compactMap { $0 }) }
  }
  return true
 }

 public static func lookupURL(_ address: String) -> URL? {
  let host = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  guard isLookupAllowed(host) else { return nil }
  var components = URLComponents()
  components.scheme = "https"
  components.host = "get.geojs.io"
  components.path = "/v1/ip/geo/" + host + ".json"
  return components.url
 }

 public static func isFresh(_ geo: ServerGeo, now: Double) -> Bool {
  let age = now - geo.checkedAt
  return age.isFinite && age >= -60 && age < ttl
 }

 /// Разбор ответа. Сервис обязан вернуть тот же адрес, который мы спросили:
 /// иначе ответ относится к другому узлу и в кэш не годится.
 public static func decode(_ data: Data, status: Int, address: String, now: Double) -> ServerGeo? {
  guard status == 200, data.count <= maxBytes else { return nil }
  struct Reply: Decodable { let ip: String?; let country: String?; let country_code: String? }
  guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
        let echoed = reply.ip, MacIdentity.validAddress(echoed) != nil else { return nil }
  let asked = address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
  guard echoed.lowercased() == asked else { return nil }
  return ServerGeo(address: asked, country: EgressLocation.clean(reply.country),
                   countryCode: EgressLocation.validCountryCode(reply.country_code), checkedAt: now)
 }
}

/// Кэш стран на диске: один файл, атомарная замена, права 0600.
/// Живёт рядом с историей графиков, поэтому перезапуск не вызывает новых запросов.
public struct ServerGeoStore {
 public static let maxBytes = 262_144
 public let url: URL

 public init(url: URL = ServerGeoStore.defaultURL) { self.url = url }

 public static var defaultURL: URL {
  FileManager.default.homeDirectoryForCurrentUser
   .appendingPathComponent("Library/Application Support/macdir/geo", isDirectory: true)
   .appendingPathComponent("servers.json")
 }

 public func load() -> [String: ServerGeo] {
  guard let data = try? Data(contentsOf: url), data.count <= ServerGeoStore.maxBytes,
        let stored = try? JSONDecoder().decode([String: ServerGeo].self, from: data) else { return [:] }
  return stored.filter { !$0.key.isEmpty && $0.value.address == $0.key }
 }

 /// Пишет только изменившиеся записи; ошибки не ломают мониторинг.
 @discardableResult
 public func save(_ values: [String: ServerGeo]) -> Bool {
  let directory = url.deletingLastPathComponent()
  do {
   try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                           attributes: [.posixPermissions: 0o700])
   let encoder = JSONEncoder()
   encoder.outputFormatting = [.sortedKeys]
   guard let data = try? encoder.encode(values), data.count <= ServerGeoStore.maxBytes else { return false }
   let temporary = directory.appendingPathComponent(".servers-\(UUID().uuidString).json")
   try data.write(to: temporary, options: [.atomic])
   try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)
   _ = try? FileManager.default.replaceItemAt(url, withItemAt: temporary)
   return true
  } catch {
   return false
  }
 }

 /// Убирает записи серверов, которых больше нет в парке.
 public func prune(keeping ids: Set<String>) {
  let stored = load()
  let kept = stored.filter { ids.contains($0.key) }
  if kept.count != stored.count { save(kept) }
 }
}
