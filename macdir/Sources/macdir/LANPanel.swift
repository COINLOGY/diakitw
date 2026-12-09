import SwiftUI
import AppKit
import Foundation
import MacdirCore

/// Состояние раздела «Устройства в сети». Скан идёт в самом приложении:
/// никаких серверов, только локальная сеть этого Mac.
@MainActor final class LANModel: ObservableObject {
 @Published var devices: [LANDevice] = []
 @Published var interfaces: [LANInterface] = []
 /// nil — сканировать все подходящие сети сразу.
 @Published var selected: String?
 /// Порты для короткой пробы: список можно изменить, он сохраняется.
 @Published var portsText = LANModel.storedPortsText()
 @Published var status = "Скан ещё не запускался"
 @Published var scanning = false
 @Published var lastScan: Double?
 @Published var report: LANScanReport?
 @Published var access = ""
 @Published var autoRefresh = UserDefaults.standard.bool(forKey: "lan.autoRefresh")
 private var timer: Task<Void, Never>?

 init() {
  interfaces = LANScan.interfaces()
  selected = interfaces.first?.name
 }

 static func storedPortsText() -> String {
  UserDefaults.standard.string(forKey: "lan.portsText") ?? "22, 80, 443, 445, 548, 62078"
 }
 /// Разбор строки портов: только числа 1…65535, без повторов, максимум восемь.
 var ports: [Int] {
  var seen = Set<Int>()
  var result: [Int] = []
  for chunk in portsText.split(whereSeparator: { ",; ".contains($0) }) {
   guard let value = Int(chunk), (1...65535).contains(value), seen.insert(value).inserted else { continue }
   result.append(value)
   if result.count == 8 { break }
  }
  return result
 }
 func checkAccess() {
  access = "проверяю…"
  Task { [weak self] in
   let line = await Task.detached { LANScan.accessCheck() + " · " + LANScan.arpDiagnostics() }.value
   await MainActor.run { self?.access = line }
  }
 }
 /// Системная панель «Локальная сеть» — там включается доступ для diakitw.
 func openPrivacySettings() {
  guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork") else { return }
  NSWorkspace.shared.open(url)
 }
 func setPortsText(_ value: String) {
  portsText = value
  UserDefaults.standard.set(value, forKey: "lan.portsText")
 }
 func setInterface(_ name: String?) {
  selected = name
  UserDefaults.standard.set(name ?? "", forKey: "lan.interface")
 }

 func scan() {
  guard !scanning else { return }
  scanning = true
  status = "Скан начат"
  let name = selected
  let ports = ports
  Task { [weak self] in
   let report = await LANScan.scan(interface: name, ports: ports) { line in
    Task { [weak self] in await MainActor.run { self?.status = line } }
   }
   guard let self else { return }
   self.devices = report.devices
   self.report = report
   self.lastScan = Date().timeIntervalSince1970
   self.scanning = false
   if report.denied {
    self.status = "macOS не разрешил доступ к локальной сети: Системные настройки → Конфиденциальность и безопасность → Локальная сеть → включить diakitw"
   } else if report.devices.isEmpty {
    self.status = "Никто не ответил: " + report.subnet + " · опрошено " + String(report.probed)
     + " · ARP " + String(report.arpEntries) + " · всего в ARP " + String(report.globalARP)
     + " · Bonjour " + String(report.bonjour)
     + (report.interfaces.count > 1 ? " · сетей " + String(report.interfaces.count) : "")
   } else {
    self.status = "Устройств: " + String(report.devices.count) + " · " + report.subnet
   }
   self.schedule()
  }
 }

 func setAuto(_ value: Bool) {
  autoRefresh = value
  UserDefaults.standard.set(value, forKey: "lan.autoRefresh")
  schedule()
 }

 /// Повтор раз в минуту, только пока включено автообновление.
 private func schedule() {
  timer?.cancel(); timer = nil
  guard autoRefresh else { return }
  timer = Task { [weak self] in
   while !Task.isCancelled {
    try? await Task.sleep(nanoseconds: 60_000_000_000)
    guard !Task.isCancelled else { return }
    await MainActor.run { [weak self] in self?.scan() }
   }
  }
 }
}

struct LANPanel: View {
 @StateObject private var model = LANModel()

 var body: some View {
  ScrollView {
   VStack(alignment: .leading, spacing: 12) {
    HStack(spacing: 10) {
     Label("Устройства в сети", systemImage: "wifi.router").font(.largeTitle.bold()).fixedSize()
     Spacer()
     Picker("Сеть", selection: Binding<String?>(get: { model.selected },
                                               set: { model.setInterface($0) })) {
      Text("Все сети").tag(String?.none)
      ForEach(model.interfaces) { item in Text(item.subtitle).tag(String?.some(item.name)) }
     }.frame(width: 250)
      .help("Какую сеть сканировать: конкретный интерфейс или все сразу")
     TextField("порты: 22, 80, 443", text: Binding(get: { model.portsText },
                                                 set: { model.setPortsText($0) }))
      .textFieldStyle(.roundedBorder).frame(width: 210)
      .help("Порты для короткой TCP-пробы через запятую, до восьми. Пусто — порты не проверяются")
     ModeChip(title: "Автообновление", systemImage: "arrow.triangle.2.circlepath",
              isOn: model.autoRefresh) { model.setAuto(!model.autoRefresh) }
     Button("Проверить доступ") { model.checkAccess() }
      .help("Одно подключение к шлюзу: сразу видно, закрыт ли доступ к локальной сети")
     Button("Настройки…") { model.openPrivacySettings() }
      .help("Открыть раздел «Локальная сеть» в настройках конфиденциальности")
     Button("Сканировать") { model.scan() }.disabled(model.scanning)
    }

    HStack(spacing: 8) {
     if model.scanning { ProgressView().controlSize(.small) }
     Text(model.status).font(.caption).foregroundStyle(.secondary)
     Spacer()
     if let report = model.report {
      Text("ARP " + String(report.arpEntries) + " · " + String(format: "%.1f с", report.elapsed))
       .font(.caption).foregroundStyle(.secondary)
     }
     if let last = model.lastScan {
      Text("последний скан: " + Self.clock(last)).font(.caption).foregroundStyle(.secondary)
     }
    }

    if model.devices.isEmpty {
     VStack(alignment: .leading, spacing: 4) {
      Text("Список пуст. Нажмите «Сканировать»: приложение опросит адреса вашей подсети и покажет устройства, которые на них ответили.")
      if !model.access.isEmpty {
       Text("Доступ: " + model.access)
      }
      if let report = model.report, report.globalARP == 0, report.bonjour == 0 {
       Text("Ни таблица ARP, ни службы Bonjour ничего не отдали: macOS не даёт приложению видеть локальную сеть. Нажмите «Настройки…» и включите diakitw в разделе «Локальная сеть», затем «Проверить доступ».")
      }
      if let report = model.report, report.globalARP == 0, report.bonjour > 0 {
       Text("Службы Bonjour отвечают, а ARP система не отдаёт — устройства показаны как найдены по именам, без адресов и портов.")
      }
      if let report = model.report, report.interfaces.isEmpty {
       Text("Подходящей сети не нашлось: активны только туннели (VPN) или адреса 169.254.*. Отключите VPN или подключитесь к сети.")
      }
      if let report = model.report, !report.interfaces.isEmpty, report.interfaces.count == 1 {
       Text("Сканируется: " + report.interfaces.joined(separator: " · "))
      }
     }.foregroundStyle(.secondary)
    } else {
     VStack(spacing: 0) {
      header
      ForEach(model.devices) { device in row(device) }
     }
     .background(.quaternary.opacity(0.22), in: RoundedRectangle(cornerRadius: 10))
    }

    Text("Показывается то, что видно с этого Mac: адреса подсети, ответившие на ARP, их MAC и — если удалось — имя из обратного DNS и открытые порты из короткой пробы. Молчащие устройства и клиентская изоляция Wi-Fi в список не попадут. Скан идёт только в вашей сети, ничего не отправляется наружу и на серверы.")
     .font(.caption).foregroundStyle(.secondary)
   }.padding(22)
  }
  .onAppear { if model.devices.isEmpty && !model.scanning { model.scan() } }
 }

 private var header: some View {
  HStack(spacing: 10) {
   Text("Адрес").frame(width: 120, alignment: .leading)
   Text("MAC").frame(width: 150, alignment: .leading)
   Text("Имя").frame(maxWidth: .infinity, alignment: .leading)
   Text("Производитель").frame(width: 130, alignment: .leading)
   Text("Порты").frame(width: 150, alignment: .leading)
  }
  .font(.system(size: 10, weight: .semibold))
  .foregroundStyle(.secondary)
  .padding(.horizontal, 10).padding(.vertical, 6)
 }

 private func row(_ device: LANDevice) -> some View {
  VStack(spacing: 0) {
   Divider().opacity(0.35)
   HStack(spacing: 10) {
    Text(device.ip.isEmpty ? "—" : device.ip).font(.system(size: 12, design: .monospaced))
     .frame(width: 120, alignment: .leading)
    Text(device.mac ?? "—").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
     .frame(width: 150, alignment: .leading)
    Text(device.name ?? "—").lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
    Text(device.vendor ?? "неизвестен").foregroundStyle(.secondary)
     .frame(width: 130, alignment: .leading).lineLimit(1)
    Text(device.ports.isEmpty ? "—" : device.ports.map(String.init).joined(separator: ", "))
     .font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
     .frame(width: 150, alignment: .leading).lineLimit(1)
   }
   .padding(.horizontal, 10).padding(.vertical, 6)
  }
 }

 private static func clock(_ epoch: Double) -> String {
  guard epoch.isFinite, epoch > 0 else { return "—" }
  let formatter = DateFormatter()
  formatter.locale = Locale(identifier: "ru_RU")
  formatter.dateFormat = "HH:mm:ss"
  return formatter.string(from: Date(timeIntervalSince1970: epoch))
 }
}
