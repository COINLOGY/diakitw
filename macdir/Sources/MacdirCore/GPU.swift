import Foundation
import IOKit
import CoreFoundation

public struct GPUReading: Codable, Sendable, Equatable {
 public let name: String
 public let percent: Double
 public let vram: Double?
 public let totalMB: Double?
 public let temperature: Double?
 public let watts: Double?
 public let renderer: Double?
 public let tiler: Double?

 public init?(name: String, stats: [String: Any]) {
  func value(_ key: String, limit: Double = 100) -> Double? {
   guard let n = stats[key] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
         (0...limit).contains(n.doubleValue) else { return nil }
   return n.doubleValue
  }
  guard let load = value("GPU Activity(%)") ?? value("Device Utilization %") ??
                   value("Device Utilization % at cur p-state") else { return nil }
  self.name = String(name.components(separatedBy: .controlCharacters).joined().prefix(48))
  percent = load
  vram = value("inUseVidMemoryBytes", limit: 1e15)
  totalMB = value("VRAM,totalMB", limit: 1048576).flatMap { $0 > 0 ? $0 : nil }
  temperature = value("Temperature(C)", limit: 150)
  watts = value("Total Power(W)", limit: 10000)
  renderer = value("Renderer Utilization %")
  tiler = value("Tiler Utilization %")
 }

 public var sensors: String {
  var values: [String] = []
  if let temperature { values.append(String(format: "%.0f °C", temperature)) }
  if let watts { values.append(String(format: "%g Вт", watts)) }
  return values.joined(separator: " · ")
 }

 public var details: String {
  var lines = [name + " · " + MetricPresentation.percent(percent)]
  if let vram {
   let total = totalMB.map { String(format: " / %g", $0 / 1024) } ?? ""
   let used = String(format: "%.2f", vram / 1073741824).replacingOccurrences(of: ".", with: ",")
   lines.append("VRAM " + used + total + " ГиБ")
  }
  if !sensors.isEmpty { lines.append(sensors) }
  if let renderer { lines.append("Renderer " + MetricPresentation.percent(renderer)) }
  if let tiler { lines.append("Tiler " + MetricPresentation.percent(tiler)) }
  return lines.joined(separator: " · ")
 }

 public static func remote(_ raw: Any?) -> [Self] {
  guard let items = raw as? [[String: Any]] else { return [] }
  return items.prefix(32).compactMap { row in
   guard let label = row["name"] as? String else { return nil }
   return Self(name: label, stats: row)
  }
 }
}

// Only one driver read in flight. A slow driver cannot block the network sampler.
final class GPUReader: @unchecked Sendable {
 private let lock = NSLock()
 private var busy = false
 private var latest: [GPUReading] = []
 private var stamp = -Double.infinity

 func poll() -> [GPUReading] {
  lock.lock()
  defer { lock.unlock() }
  let now = ProcessInfo.processInfo.systemUptime
  if !busy {
   busy = true
   DispatchQueue.global(qos: .utility).async { [self] in
    let values = Self.read()
    self.lock.lock()
    self.latest = values
    self.stamp = now
    self.busy = false
    self.lock.unlock()
   }
  }
  return now - stamp <= 4 ? latest : []
 }

 private static func read() -> [GPUReading] {
  var iterator: io_iterator_t = 0
  guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return [] }
  defer { IOObjectRelease(iterator) }
  var readings: [GPUReading] = []
  var seen = Set<UInt64>()
  while true {
   let service = IOIteratorNext(iterator)
   guard service != 0 else { break }
   defer { IOObjectRelease(service) }
   var id: UInt64 = 0
   let identified = IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS && id != 0
   if identified && seen.contains(id) { continue }
   func property(_ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
   }
   guard var stats = property("PerformanceStatistics") as? [String: Any] else { continue }
   let driver = property("IOClass") as? String ?? ""
   var name: String
   if stats["GPU Activity(%)"] != nil || driver.contains("AMD") { name = "AMD Radeon" }
   else if driver.contains("Intel") { name = "Intel GPU" }
   else if driver.contains("AGX") || stats["Tiler Utilization %"] != nil { name = "Apple GPU" }
   else { name = driver.isEmpty ? "GPU" : driver }
   if driver.contains("AMD") || driver.contains("Intel") {
    var parent: io_registry_entry_t = 0
    if IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS {
     defer { IOObjectRelease(parent) }
     func pci(_ key: String) -> Any? {
      IORegistryEntryCreateCFProperty(parent, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
     }
     let model = pci("model")
     let decoded = (model as? Data).flatMap { String(data: $0.prefix { $0 != 0 }, encoding: .utf8) }
     if let label = decoded ?? (model as? String), !label.isEmpty { name = label }
     let capacity = pci("VRAM,totalMB")
     if let bytes = capacity as? Data, bytes.count == 4 || bytes.count == 8 {
      stats["VRAM,totalMB"] = bytes.reversed().reduce(UInt64(0)) { ($0 << 8) | UInt64($1) }
     } else if let size = capacity as? NSNumber {
      stats["VRAM,totalMB"] = size
     }
    }
   }
   if let reading = GPUReading(name: name, stats: stats) {
    if identified { seen.insert(id) }
    readings.append(reading)
   }
  }
  return readings
 }
}
