import Foundation
import Darwin

/// Устройство в локальной сети. Поля заполняются только тем, что удалось
/// увидеть: MAC из таблицы ARP, имя из обратного DNS, открытые порты из
/// короткой пробы. Неизвестное остаётся пустым, а не выдуманным.
public struct LANDevice: Identifiable, Codable, Equatable {
 public let ip: String
 public var mac: String?
 public var name: String?
 public var vendor: String?
 public var ports: [Int]
 public var lastSeen: Double
 public var id: String { ip.isEmpty ? "name:" + (name ?? "") : ip }

 public init(ip: String, mac: String? = nil, name: String? = nil,
             vendor: String? = nil, ports: [Int] = [], lastSeen: Double = 0) {
  self.ip = ip; self.mac = mac; self.name = name
  self.vendor = vendor; self.ports = ports; self.lastSeen = lastSeen
 }

 /// Числовой ключ для сортировки по адресу, а не по строке.
 var sortKey: UInt32 {
  var raw: UInt32 = 0
  guard inet_pton(AF_INET, ip, &raw) == 1 else { return 0 }
  return UInt32(bigEndian: raw)
 }
}

/// Сетевой интерфейс с адресом и маской: по нему считается диапазон поиска.
public struct LANInterface: Identifiable, Hashable {
 public let name: String
 public let address: String
 public let prefix: Int
 public var id: String { name + "/" + address }
 public var subtitle: String { name + " · " + address + "/" + String(prefix) }
}

/// Итог прохода: сами устройства и то, по какой сети шёл поиск. Без этих
/// чисел «0 устройств» ничего не объясняет.
public struct LANScanReport {
 public init(devices: [LANDevice], interface: String, subnet: String, probed: Int,
             arpEntries: Int, denied: Bool, elapsed: Double,
             interfaces: [String] = [], globalARP: Int = 0, bonjour: Int = 0) {
  self.devices = devices; self.interface = interface; self.subnet = subnet
  self.probed = probed; self.arpEntries = arpEntries
  self.denied = denied; self.elapsed = elapsed
  self.interfaces = interfaces; self.globalARP = globalARP
  self.bonjour = bonjour
 }
 public var devices: [LANDevice]
 public var interface: String
 public var subnet: String
 public var probed: Int
 public var arpEntries: Int
 public var denied: Bool
 public var elapsed: Double
 /// Сколько подходящих интерфейсов нашлось и сколько записей в ARP всего:
 /// по этим двум числам видно, дело в разрешении или в выборе сети.
 public var interfaces: [String]
 public var globalARP: Int
 /// Сколько устройств нашлось службами Bonjour — независимо от таблицы ARP.
 public var bonjour: Int
}

 /// Сканирование локальной сети из самого приложения: без сервера, без root.
/// Присутствие определяется по таблице ARP после короткого UDP-опроса каждого
/// адреса: ядро само разрешает MAC. Имена — обратный DNS, порты — TCP-проба.
public enum LANScan {
 /// Больше /22 не сканируем: это уже не «домашняя сеть», а чужая инфраструктура.
 public static let maxHosts = 1024
 public static let probePorts = [22, 80, 443, 445, 548, 62078]

 public static func interfaces() -> [LANInterface] {
  var result: [LANInterface] = []
  var head: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&head) == 0, let first = head else { return [] }
  defer { freeifaddrs(first) }
  var cursor: UnsafeMutablePointer<ifaddrs>? = first
  while let entry = cursor {
   defer { cursor = entry.pointee.ifa_next }
   let flags = Int32(entry.pointee.ifa_flags)
   guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
   // utun/awdl/llw/bridge — туннели, AWDL и мосты: там либо нет соседей,
   // либо это служебные адреса 169.254.*, и скан вернул бы ноль устройств.
   let name = String(cString: entry.pointee.ifa_name)
   let service: Set<String> = ["awdl", "llw", "utun", "ipsec", "bridge", "ap", "anpi", "gif", "stf", "vmenet"]
   guard !service.contains(where: { name.hasPrefix($0) }) else { continue }
   guard let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
   var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
   guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                     nil, 0, NI_NUMERICHOST) == 0 else { continue }
   let address = String(cString: host)
   guard !address.hasPrefix("169.254.") else { continue }
   var prefix = 24
   if let mask = entry.pointee.ifa_netmask {
    let value = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
    prefix = bitCount(UInt32(bigEndian: value))
   }
   // /31 и /32 — это не сеть с соседями, сканировать там нечего.
   guard prefix >= 16, prefix <= 30 else { continue }
   result.append(LANInterface(name: name, address: address, prefix: prefix))
  }
  return result.sorted { $0.name < $1.name }
 }

 public static func bitCount(_ mask: UInt32) -> Int {
  var count = 0, value = mask
  while value & 0x8000_0000 != 0 { count += 1; value <<= 1 }
  return count
 }

 /// Адреса для опроса: сеть и широковещательный адрес исключены.
 public static func hosts(in interface: LANInterface) -> [String] {
  var raw: UInt32 = 0
  guard inet_pton(AF_INET, interface.address, &raw) == 1 else { return [] }
  let ip = UInt32(bigEndian: raw)
  let prefix = min(32, max(16, interface.prefix))
  let mask: UInt32 = prefix == 0 ? 0 : UInt32.max << (32 - UInt32(prefix))
  let network = ip & mask
  let broadcast = network | ~mask
  var hosts: [String] = []
  var candidate = network &+ 1
  while candidate < broadcast, hosts.count < maxHosts {
   var value = candidate.bigEndian
   var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
   if inet_ntop(AF_INET, &value, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil {
    hosts.append(String(cString: buffer))
   }
   candidate &+= 1
  }
  return hosts
 }

 /// Разрешение адресов в MAC: по одному пустому UDP-пакету на адрес, затем ARP.
 public static func poke(_ hosts: [String]) -> (sent: Int, denied: Bool) {
  let fd = socket(AF_INET, SOCK_DGRAM, 0)
  guard fd >= 0 else { return (0, false) }
  defer { close(fd) }
  var sent = 0
  var denied = false
  var one: UInt8 = 0
  for host in hosts {
   var address = sockaddr_in()
   address.sin_family = sa_family_t(AF_INET)
   address.sin_port = in_port_t(9).bigEndian
   guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { continue }
   let written = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
     sendto(fd, &one, 1, 0, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
    }
   }
   if written >= 0 { sent += 1 }
   else if errno == EACCES || errno == EPERM { denied = true }
  }
  return (sent, denied)
 }

 /// Шлюз по умолчанию. Нужен, чтобы первый же запрос в сеть показал macOS
 /// диалог «доступ к локальной сети»: без него скан молча возвращает ноль.
 public static func defaultGateway() -> String? {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/sbin/route")
  process.arguments = ["-n", "get", "default"]
  let pipe = Pipe(); process.standardOutput = pipe; process.standardError = Pipe()
  do { try process.run() } catch { return nil }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
   let text = line.trimmingCharacters(in: .whitespaces)
   guard text.hasPrefix("gateway:") else { continue }
   let value = text.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
   return value.isEmpty ? nil : value
  }
  return nil
 }

 /// Таблица ARP: `? (192.168.1.1) at 3c:22:fb:... on en0 ifscope [ethernet]`.
 public static func arpTable() -> [String: String] {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/sbin/arp")
  process.arguments = ["-an"]
  let pipe = Pipe(); process.standardOutput = pipe; process.standardError = Pipe()
  do { try process.run() } catch { return [:] }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  var table: [String: String] = [:]
  for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
   guard let open = line.firstIndex(of: "("), let close = line.firstIndex(of: ")") else { continue }
   let host = String(line[line.index(after: open)..<close])
   let rest = line[line.index(after: close)...]
   guard let at = rest.range(of: " at ") else { continue }
   let tail = rest[at.upperBound...].prefix { $0 != " " }
   let mac = String(tail).uppercased()
   // Несколько записей на один адрес бывает при смене сетевой карты: держим
   // последнюю, но не incomplete-заглушку.
   guard mac.count == 17, !mac.contains("INCOMPLETE") else { continue }
   table[host] = mac
  }
  return table
 }

 /// Диагностика таблицы ARP: код возврата и число строк. Пустая таблица при
 /// работающем интернете означает, что macOS не показывает соседей этому
 /// приложению, — то есть выключен доступ к локальной сети.
 public static func arpDiagnostics() -> String {
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/sbin/arp")
  process.arguments = ["-an"]
  let pipe = Pipe(); process.standardOutput = pipe; process.standardError = Pipe()
  do { try process.run() } catch { return "arp не запустился" }
  let data = pipe.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").count
  return "arp: код " + String(process.terminationStatus) + ", строк " + String(lines)
 }

 /// Быстрая проверка доступа к локальной сети: одно TCP-подключение к шлюзу.
 /// «Запрещено» — это отказ системы, «нет ответа» — сеть молчит.
 public static func accessCheck() -> String {
  guard let gateway = defaultGateway() else { return "шлюз не определён" }
  let started = Date()
  let reachable = portOpen(gateway, port: 445, timeout: 0.6)
  let spent = String(format: "%.1f", Date().timeIntervalSince(started))
  return reachable ? "доступ есть: " + gateway + " ответил за " + spent + " с"
                   : "шлюз " + gateway + " не ответил за " + spent + " с — доступ закрыт или сеть изолирует клиентов"
 }

 /// Имя из обратного DNS с общим бюджетом: медленный ответ не должен
 /// задерживать список. Что не успели — останется без имени.
 public static func names(for hosts: [String], budget: TimeInterval = 2.0) -> [String: String] {
  let deadline = Date().addingTimeInterval(budget)
  var result: [String: String] = [:]
  for host in hosts {
   guard Date() < deadline else { break }
   var address = sockaddr_in()
   address.sin_family = sa_family_t(AF_INET)
   guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { continue }
   var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
   let status = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
     getnameinfo(socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size),
                 &buffer, socklen_t(buffer.count), nil, 0, NI_NAMEREQD)
    }
   }
   guard status == 0 else { continue }
   let name = String(cString: buffer)
   if !name.isEmpty { result[host] = name }
  }
  return result
 }

 /// TCP-проба: короткий неблокирующий connect, true если порт принимает.
 public static func portOpen(_ ip: String, port: Int, timeout: TimeInterval = 0.35) -> Bool {
  if ip.contains(":") { return portOpen6(ip, port: port, timeout: timeout) }
  var address = sockaddr_in()
  address.sin_family = sa_family_t(AF_INET)
  address.sin_port = in_port_t(UInt16(port)).bigEndian
  guard inet_pton(AF_INET, ip, &address.sin_addr) == 1 else { return false }
  let fd = socket(AF_INET, SOCK_STREAM, 0)
  guard fd >= 0 else { return false }
  defer { close(fd) }
  let flags = fcntl(fd, F_GETFL, 0)
  guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) >= 0 else { return false }
  let connected = withUnsafePointer(to: &address) { pointer in
   pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
    connect(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_in>.size))
   }
  }
  if connected == 0 { return true }
  guard errno == EINPROGRESS else { return false }
  var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
  let ready = poll(&descriptor, 1, Int32(timeout * 1000))
  guard ready > 0 else { return false }
  var error: Int32 = 0
  var length = socklen_t(MemoryLayout<Int32>.size)
  guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else { return false }
  return error == 0
 }

 /// То же для IPv6: без этого у найденных Bonjour устройств не видно портов.
 public static func portOpen6(_ ip: String, port: Int, timeout: TimeInterval = 0.35) -> Bool {
  var address = sockaddr_in6()
  address.sin6_family = sa_family_t(AF_INET6)
  address.sin6_port = in_port_t(UInt16(port)).bigEndian
  let plain = ip.split(separator: "%").first.map(String.init) ?? ip
  guard inet_pton(AF_INET6, plain, &address.sin6_addr) == 1 else { return false }
  let fd = socket(AF_INET6, SOCK_STREAM, 0)
  guard fd >= 0 else { return false }
  defer { close(fd) }
  let flags = fcntl(fd, F_GETFL, 0)
  guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) >= 0 else { return false }
  let connected = withUnsafePointer(to: &address) { pointer in
   pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
    connect(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_in6>.size))
   }
  }
  if connected == 0 { return true }
  guard errno == EINPROGRESS else { return false }
  var descriptor = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
  guard poll(&descriptor, 1, Int32(timeout * 1000)) > 0 else { return false }
  var error: Int32 = 0
  var length = socklen_t(MemoryLayout<Int32>.size)
  guard getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 else { return false }
  return error == 0
 }

 /// Адреса этого Mac: их не надо показывать как соседей.
 public static func localAddresses() -> Set<String> {
  var result: Set<String> = []
  for item in interfaces() { result.insert(item.address) }
  return result
 }

 /// Известные производители по первым трём байтам MAC. Список намеренно
 /// короткий: показываем только уверенное совпадение, остальное — «неизвестен».
 public static func vendor(for mac: String?) -> String? {
  guard let mac else { return nil }
  let prefix = String(mac.prefix(8)).uppercased()
  let table: [String: String] = [
   "3C:22:FB": "Apple", "F0:18:98": "Apple", "A4:83:E7": "Apple",
   "8C:85:90": "Apple", "DC:A9:04": "Apple", "F4:5C:89": "Apple",
   "B8:27:EB": "Raspberry Pi", "DC:A6:32": "Raspberry Pi", "E4:5F:01": "Raspberry Pi",
   "24:0A:C4": "Espressif", "84:F3:EB": "Espressif", "A0:20:A6": "Espressif",
   "00:1A:79": "TP-Link", "50:C7:BF": "TP-Link", "A4:2B:B0": "TP-Link",
   "F4:F2:6D": "TP-Link", "B0:BE:76": "TP-Link",
   "00:0C:29": "VMware", "00:50:56": "VMware", "08:00:27": "VirtualBox",
   "B4:FB:E4": "Ubiquiti", "78:8A:20": "Ubiquiti", "24:5A:4C": "Ubiquiti",
   "2C:3A:E8": "Espressif", "48:3F:DA": "Espressif",
   "00:1E:C2": "Apple", "AC:BC:32": "Apple", "F8:FF:C2": "Apple",
   "38:18:4C": "Samsung", "8C:77:12": "Samsung", "E8:50:8B": "Samsung",
   "64:B5:C6": "Xiaomi", "78:11:DC": "Xiaomi", "F0:B4:29": "Xiaomi",
   "00:E0:4C": "Realtek", "52:54:00": "QEMU",
   "18:FE:34": "Espressif", "60:01:94": "Espressif",
   "00:17:88": "Philips Hue", "EC:B5:FA": "Philips Hue",
   "D8:31:34": "Roku", "B0:A7:37": "Roku",
   "3C:5A:B4": "Google", "F4:F5:D8": "Google", "1C:F2:9A": "Google",
   "AC:63:BE": "Amazon", "F0:27:2D": "Amazon", "68:37:E9": "Amazon",
   "00:11:32": "Synology", "00:1B:63": "Apple", "9C:20:7B": "Apple"
  ]
  return table[prefix]
 }

/// Полный проход: интерфейс → опрос → ARP → имена → порты.
 /// Полный проход. `interface` — имя сети или nil для всех сетей сразу,
 /// `ports` — что проверять на найденных устройствах (не больше восьми).
 public static func scan(interface name: String? = nil, ports wanted: [Int] = LANScan.probePorts,
                         progress: @escaping (String) -> Void = { _ in }) async -> LANScanReport {
  let started = Date()
  let all = interfaces()
  let global = arpTable().count
  let ports = Array(wanted.filter { (1...65535).contains($0) }.prefix(8))
  func report(_ devices: [LANDevice], _ subnet: String, _ probed: Int,
              _ matched: Int, _ denied: Bool) -> LANScanReport {
   LANScanReport(devices: devices, interface: name ?? "все сети", subnet: subnet,
                 probed: probed, arpEntries: matched, denied: denied,
                 elapsed: Date().timeIntervalSince(started),
                 interfaces: all.map { $0.subtitle }, globalARP: global)
  }
  guard !all.isEmpty else {
   progress("Нет сети для сканирования: активны только туннели или link-local")
   return report([], "нет подходящей сети", 0, 0, false)
  }
  let ordered = name == nil ? all : (all.filter { $0.name == name } + all.filter { $0.name != name })
  var merged: [String: LANDevice] = [:]
  var probed = 0, matchedTotal = 0
  var denied = false
  var scanned: [String] = []

  for item in ordered {
   let hosts = hosts(in: item)
   guard !hosts.isEmpty else { continue }
   if scanned.isEmpty, let gateway = defaultGateway() {
    // Первый запрос к шлюзу показывает macOS диалог доступа к локальной сети.
    _ = portOpen(gateway, port: 80, timeout: 0.3)
   }
   progress("Опрос " + String(hosts.count) + " адресов в " + item.subtitle)
   let poked = poke(hosts)
   probed += poked.sent
   denied = denied || poked.denied
   try? await Task.sleep(nanoseconds: 700_000_000)
   let table = arpTable()
   let subnet = Set(hosts)
   let keys = table.keys.filter { subnet.contains($0) }
   matchedTotal += keys.count
   progress("ARP: " + String(keys.count) + " из " + String(hosts.count))
   for ip in keys where merged[ip] == nil {
    merged[ip] = LANDevice(ip: ip, mac: table[ip], vendor: vendor(for: table[ip]),
                           lastSeen: Date().timeIntervalSince1970)
   }
   scanned.append(item.subtitle)
   // Выбрана конкретная сеть — по ней и заканчиваем; «все сети» идут до конца.
   if name != nil, !keys.isEmpty { break }
  }

  // Bonjour работает независимо от таблицы ARP: службы объявляют сами
  // устройства, и этот путь вызывает системный запрос доступа к сети.
  progress("Поиск через Bonjour")
  let bonjour = await LANBrowse.devices(timeout: 3.5)
  let own = localAddresses()
  for device in bonjour {
   let clean = device.ip.split(separator: "%").first.map(String.init) ?? device.ip
   guard !own.contains(clean) else { continue }
   if !clean.isEmpty, var existing = merged[clean] {
    existing.name = existing.name ?? device.name
    existing.vendor = existing.vendor ?? device.vendor
    merged[clean] = existing
   } else if clean.isEmpty, let name = device.name, !name.isEmpty {
    merged["name:" + name] = device
   } else {
    merged[clean] = merged[clean] ?? LANDevice(ip: clean, mac: device.mac, name: device.name,
                                               vendor: device.vendor, ports: device.ports,
                                               lastSeen: device.lastSeen)
   }
  }

  guard !merged.isEmpty else {
   progress("Готово: 0 устройств; ARP " + String(global) + ", Bonjour " + String(bonjour.count))
   return LANScanReport(devices: [], interface: name ?? "все сети",
                        subnet: scanned.joined(separator: " · "), probed: probed,
                        arpEntries: matchedTotal, denied: denied,
                        elapsed: Date().timeIntervalSince(started),
                        interfaces: all.map { $0.subtitle }, globalARP: global,
                        bonjour: bonjour.count)
  }

  var devices = Array(merged.values)
  let numbered = devices.map { $0.ip }.filter { !$0.isEmpty }
  let resolved = names(for: Array(numbered.prefix(24)))
  for idx in devices.indices {
   if let name = resolved[devices[idx].ip], !devices[idx].ip.isEmpty { devices[idx].name = name }
  }
  progress("Проверяю порты: " + (ports.isEmpty ? "не выбраны" : ports.map(String.init).joined(separator: ",")))
  if !ports.isEmpty {
   let snapshot = devices
   var portsByHost: [String: [Int]] = [:]
   await withTaskGroup(of: (String, Int, Bool).self) { group in
    for device in snapshot where !device.ip.isEmpty {
     for port in ports {
      group.addTask { (device.ip, port, portOpen(device.ip, port: port)) }
     }
    }
    for await result in group {
     guard result.2 else { continue }
     portsByHost[result.0, default: []].append(result.1)
    }
   }
   for idx in devices.indices { devices[idx].ports = (portsByHost[devices[idx].ip] ?? []).sorted() }
  }
  devices.sort { left, right in
   if left.ip.isEmpty != right.ip.isEmpty { return !left.ip.isEmpty }
   return left.sortKey < right.sortKey
  }
  progress("Готово: " + String(devices.count) + " устройств, из них Bonjour " + String(bonjour.count))
  return LANScanReport(devices: devices, interface: name ?? "все сети",
                       subnet: scanned.joined(separator: " · "), probed: probed,
                       arpEntries: matchedTotal, denied: denied,
                       elapsed: Date().timeIntervalSince(started),
                       interfaces: all.map { $0.subtitle }, globalARP: global,
                       bonjour: bonjour.count)
 }
}
