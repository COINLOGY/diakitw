import Foundation
import Network
import Darwin

/// Поиск устройств через Bonjour (mDNS).
///
/// Это тот же механизм, которым macOS показывает принтеры, Apple TV и колонки,
/// и он же надёжно вызывает системный запрос «доступ к локальной сети» — в
/// отличие от прямых UDP-пакетов, которые система может молча отбросить, так и
/// не показав пользователю диалог.
public enum LANBrowse {
 /// Службы, по которым видно почти всю бытовую и офисную технику.
 public static let types: [String] = [
  "_airplay._tcp.", "_raop._tcp.", "_googlecast._tcp.", "_spotify-connect._tcp.",
  "_ipp._tcp.", "_ipps._tcp.", "_ippusb._tcp.", "_printer._tcp.", "_pdl-datastream._tcp.",
  "_smb._tcp.", "_afpovertcp._tcp.", "_ssh._tcp.", "_sftp-ssh._tcp.",
  "_homekit._tcp.", "_hap._tcp.", "_companion-link._tcp.", "_device-info._tcp.",
  "_workstation._tcp.", "_http._tcp.", "_https._tcp.", "_rtsp._tcp."
 ]

 /// Однократный просмотр: имена, типы служб и, если удалось, адреса.
 public static func devices(timeout: TimeInterval = 4) async -> [LANDevice] {
  var byKey: [String: LANDevice] = [:]
  await withTaskGroup(of: [LANDevice].self) { group in
   for type in types { group.addTask { await browse(type, timeout: timeout) } }
   for await list in group {
    for device in list {
     let key = device.ip.isEmpty ? "name:" + (device.name ?? "") : device.ip
     guard !key.isEmpty, key != "name:" else { continue }
     if let existing = byKey[key] {
      // Один и тот же аппарат объявляет несколько служб: склеиваем.
      if existing.ip.isEmpty, !device.ip.isEmpty { byKey[key] = device; continue }
      if existing.vendor == nil { byKey[key] = LANDevice(ip: existing.ip, mac: existing.mac,
                                                          name: existing.name ?? device.name,
                                                          vendor: device.vendor,
                                                          ports: existing.ports, lastSeen: existing.lastSeen) }
      continue
     }
     byKey[key] = device
    }
   }
  }
  return Array(byKey.values).sorted { ($0.ip.isEmpty ? "~" : $0.ip) < ($1.ip.isEmpty ? "~" : $1.ip) }
 }

 /// Просмотр одной службы: собираем имена и сразу пробуем получить адрес.
 static func browse(_ type: String, timeout: TimeInterval) async -> [LANDevice] {
  let found = await withCheckedContinuation { (continuation: CheckedContinuation<[NWEndpoint], Never>) in
   let queue = DispatchQueue(label: "lan.browse" + type)
   let parameters = NWParameters.tcp
   parameters.includePeerToPeer = true
   let browser = NWBrowser(for: .bonjour(type: type, domain: nil), using: parameters)
   let box = OnceBox()
   var endpoints: [NWEndpoint] = []
   browser.browseResultsChangedHandler = { results, _ in
    endpoints = results.map { $0.endpoint }
   }
   browser.stateUpdateHandler = { state in
    if case .failed = state {
     box.once { browser.cancel(); continuation.resume(returning: endpoints) }
    }
   }
   browser.start(queue: queue)
   queue.asyncAfter(deadline: .now() + timeout) {
    box.once { browser.cancel(); continuation.resume(returning: endpoints) }
   }
  }
  var devices: [LANDevice] = []
  for endpoint in found.prefix(16) {
   guard case let .service(name: name, type: _, domain: _, interface: _) = endpoint else { continue }
   var address = await resolve(endpoint, timeout: 1.2) ?? ""
   address = address.split(separator: "%").first.map(String.init) ?? address
   // Link-local адрес мало о чём говорит: пробуем получить обычный IPv4 по
   // имени службы — тогда один и тот же аппарат не двоится в списке.
   if address.isEmpty || address.contains(":") {
    if let v4 = ipv4(forName: pretty(name)) { address = v4 }
   }
   devices.append(LANDevice(ip: address, mac: nil, name: pretty(name),
                            vendor: label(for: type), ports: [],
                            lastSeen: Date().timeIntervalSince1970))
  }
  return devices
 }

 /// Адрес из Bonjour-имени: Network.framework сам разрешает службу.
 static func resolve(_ endpoint: NWEndpoint, timeout: TimeInterval) async -> String? {
  await withCheckedContinuation { (continuation: CheckedContinuation<String?, Never>) in
   let queue = DispatchQueue(label: "lan.resolve")
   let connection = NWConnection(to: endpoint, using: .tcp)
   let box = OnceBox()
   connection.stateUpdateHandler = { state in
    switch state {
    case .ready:
     if let remote = connection.currentPath?.remoteEndpoint,
        case let .hostPort(host, _) = remote {
      box.once { connection.cancel(); continuation.resume(returning: "\(host)") }
     } else {
      box.once { connection.cancel(); continuation.resume(returning: nil) }
     }
    case .failed, .cancelled:
     box.once { connection.cancel(); continuation.resume(returning: nil) }
    default:
     break
    }
   }
   connection.start(queue: queue)
   queue.asyncAfter(deadline: .now() + timeout) {
    box.once { connection.cancel(); continuation.resume(returning: nil) }
   }
  }
 }

 /// IPv4 по имени службы: `<имя>.local` отвечает A-записью через mDNS.
 /// Так принтер, телевизор и роутер получают привычный адрес, а не only-IPv6.
 public static func ipv4(forName name: String) -> String? {
  let host = name.hasSuffix(".local") ? name : name + ".local"
  var hints = addrinfo()
  hints.ai_family = AF_INET
  hints.ai_socktype = SOCK_STREAM
  var info: UnsafeMutablePointer<addrinfo>?
  guard getaddrinfo(host, nil, &hints, &info) == 0, let first = info else { return nil }
  defer { freeaddrinfo(info) }
  var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
  guard let raw = first.pointee.ai_addr else { return nil }
  var address = raw.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
  guard inet_ntop(AF_INET, &address, &buffer, socklen_t(buffer.count)) != nil else { return nil }
  let text = String(cString: buffer)
  return text.isEmpty ? nil : text
 }

 /// Имя службы приходит с экранированием и точкой на конце — приводим к виду.
 static func pretty(_ raw: String) -> String {
  var text = raw.replacingOccurrences(of: "\\032", with: " ")
   .replacingOccurrences(of: "\\056", with: ".")
   .replacingOccurrences(of: "\\-", with: "-")
  if text.hasSuffix(".") { text.removeLast() }
  return text.isEmpty ? raw : text
 }

 /// Что это за аппарат — по типу службы, а не по догадке.
 static func label(for type: String) -> String {
  switch type {
  case "_airplay._tcp.", "_raop._tcp.": return "AirPlay"
  case "_googlecast._tcp.": return "Chromecast"
  case "_spotify-connect._tcp.": return "Spotify Connect"
  case "_ipp._tcp.", "_ipps._tcp.", "_ippusb._tcp.", "_printer._tcp.", "_pdl-datastream._tcp.": return "принтер"
  case "_smb._tcp.", "_afpovertcp._tcp.": return "общий диск"
  case "_ssh._tcp.", "_sftp-ssh._tcp.": return "SSH"
  case "_homekit._tcp.", "_hap._tcp.": return "HomeKit"
  case "_companion-link._tcp.", "_device-info._tcp.": return "Apple-устройство"
  case "_workstation._tcp.": return "рабочая станция"
  case "_http._tcp.", "_https._tcp.": return "веб-интерфейс"
  case "_rtsp._tcp.": return "камера"
  default: return type.replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "._tcp.", with: "")
  }
 }
}

/// Продолжение должно завершиться ровно один раз, иначе падение.
final class OnceBox {
 private let lock = NSLock()
 private var done = false
 func once(_ body: () -> Void) {
  lock.lock()
  if done { lock.unlock(); return }
  done = true
  lock.unlock()
  body()
 }
}
