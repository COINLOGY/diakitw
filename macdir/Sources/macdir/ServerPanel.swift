import SwiftUI
import UniformTypeIdentifiers
import AppKit
import MacdirCore


/// Вид карточки сервера: владелец выбирает в меню «Вид», выбор хранится
/// в UserDefaults и переживает перезапуск. `gauges` — прежний вид приборами.
enum ServerCardStyle: String, CaseIterable, Identifiable {
 case gauges, tiles, rings, rows, needles, chips
 var id: String { rawValue }
 var title: String {
  switch self {
  case .gauges: return "Приборы"
  case .tiles: return "Плитки"
  case .rings: return "Кольца"
  case .rows: return "Строка"
  case .needles: return "Стрелки"
  case .chips: return "Чипы"
  }
 }
 var hint: String {
  switch self {
  case .gauges: return "Спидометры с дугами: привычный вид, шесть приборов"
  case .tiles: return "Крупное число и полоса заполнения — быстрее всего читаются"
  case .rings: return "Кольцо заполняется по доле, процент внутри"
  case .rows: return "Одна строка на сервер: весь парк на одном экране"
  case .needles: return "Узкая дуга и контрастная стрелка вместо широкой шкалы"
  case .chips: return "Четыре чипа слева, графики CPU и сети справа"
  }
 }
}

@MainActor final class ServersModel: ObservableObject {
 @Published var section = 0
 @Published var selectedServerID: String?
 @Published var configs: [ServerConfig] = []
 @Published var states: [String: ServerState] = [:]
 @Published var selections: [String: String] = [:]
 @Published var configError: String?
 @Published var inFlight: Set<String> = []
 @Published var hardwareCache = ServerHardwareCache()
 /// Страна сервера: ключ — id записи, значение — адрес и геоданные из кэша на диске.
 @Published var serverGeo: [String: ServerGeo] = [:]
 private let geoStore = ServerGeoStore()
 private var geoInFlight: Set<String> = []
 private var hardwareInFlight: Set<String> = []
 private var polling: Task<Void, Never>?
 private var visible = false
 /// Удерживает приложение от App Nap, пока идёт сбор истории.
 private var activity: NSObjectProtocol?
 /// Интервал опроса SSH и постоянный сбор — настройки владельца, переживают перезапуск.
 static let intervalChoices = [5, 10, 20, 30, 60]
 @Published var refreshInterval = ServersModel.storedInterval()
 @Published var cardStyle = ServersModel.storedCardStyle()
 @Published var backgroundCollecting = ServersModel.storedBackground()

 private var appActive = true
 private static func storedCardStyle() -> ServerCardStyle {
  guard let raw = UserDefaults.standard.string(forKey: "server.cardStyle"),
        let style = ServerCardStyle(rawValue: raw) else { return .gauges }
  return style
 }
 func setCardStyle(_ style: ServerCardStyle) {
  guard style != cardStyle else { return }
  cardStyle = style
  UserDefaults.standard.set(style.rawValue, forKey: "server.cardStyle")
 }
 static func storedInterval() -> Int {
  let value = UserDefaults.standard.integer(forKey: "server.refreshInterval")
  return intervalChoices.contains(value) ? value : 30
 }
 private static func storedBackground() -> Bool {
  UserDefaults.standard.object(forKey: "server.backgroundCollecting") as? Bool ?? true
 }
 @Published var alertSettings = ServerAlertSettings.load()
 @Published var alertsSheet = false
 @Published var alertsAuthorized = ServerNotifier.shared.authorized
 @Published var lastAlert: String?
 @Published var exportStatus: String?
 private var alertEngine = ServerAlertEngine()
 var alertsOn: Bool { alertSettings.offlineEnabled || alertSettings.cpuEnabled || alertSettings.diskEnabled }
 func applyAlerts(_ value: ServerAlertSettings) {
  let clean = value.sanitized(); clean.save(); alertSettings = clean
 }
 func requestNotifications() {
  ServerNotifier.shared.requestAuthorizationIfNeeded()
  alertsAuthorized = ServerNotifier.shared.authorized
 }
 /// Проверка канала уведомлений по требованию владельца.
 func sendTestAlert() {
  ServerNotifier.shared.post(ServerAlert(serverID: "self-test", serverName: "diakitw", kind: .offline,
                                         title: "diakitw: проверка уведомлений",
                                         body: "Если вы это видите, оповещения работают."))
 }
 /// Все серверы в один CSV: строки выровнены по моментам замеров.
 func exportHistory(_ range: ServerHistoryRange) {
  let panel = NSSavePanel()
  panel.canCreateDirectories = true
  panel.nameFieldStringValue = "diakitw-history.csv"
  guard panel.runModal() == .OK, let url = panel.url else { return }
  let now = Date().timeIntervalSince1970
  var chunks: [String] = []
  var rows = 0
  // Порядок серверов в CSV — тот же, что владелец задал в списке.
  for config in configs {
   guard let state = states[config.id] else { continue }
   let block = ServerHistoryExport.csv(server: config.name, state: state, range: range, now: now)
   let parts = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
   guard parts.count > 1 else { continue }
   rows += parts.count - 2
   chunks.append(chunks.isEmpty ? parts.joined(separator: "\n") : parts.dropFirst().joined(separator: "\n"))
  }
  guard !chunks.isEmpty else { exportStatus = "Экспорт: истории пока нет"; return }
  do {
   try chunks.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
   exportStatus = "Экспорт: \(rows) строк → \(url.lastPathComponent)"
  } catch {
   exportStatus = "Экспорт не удался: \(error.localizedDescription)"
  }
 }
 private let store = ServerConfigStore()
 private var snapshot: ServerConfigStore.Snapshot?
 private var generations: [String: UUID] = [:]
 @Published var adding = false
 @Published var removing: ServerConfig?
 @Published var managementError: String?
 @Published var editing: ServerConfig?
 @Published var draftPort = "22"
 @Published var draftAuthentication = ServerConfig.Authentication.key
 @Published var draftPassword = ""
 private var requests: [String: [ServerCancellation]] = [:]
 private var lastSaved: [String: Double] = [:]
 private static let historySaveInterval: Double = 30
 /// История графиков с диска: после перезапуска линии продолжаются.
 private func restoreHistories() {
  let now = Date().timeIntervalSince1970
  // Файлы серверов, удалённых пока приложение было закрыто, иначе остались бы навсегда.
  ServerHistoryStore.prune(keeping: Set(configs.map { $0.id }))
  for config in configs where states[config.id] == nil {
   guard let snapshot = ServerHistoryStore.load(config.id, now: now) else { continue }
   var state = ServerState(); state.restore(snapshot, now: now); states[config.id] = state
  }
 }
 /// Адрес для геозапроса: сначала явный IP из записи, иначе хост из user@host.
 private func geoAddress(_ config: ServerConfig) -> String {
  let host = config.ipAddress ?? String(config.target.split(separator: "@").last ?? "")
  return host.trimmingCharacters(in: .whitespacesAndNewlines)
 }
 private func restoreGeo() { serverGeo = geoStore.load() }
 /// Ручная страна из записи перекрывает ответ геосервиса: провайдер может
 /// определить хостинг неверно, а владелец знает, где машина на самом деле.
 func displayGeo(_ config: ServerConfig) -> ServerGeo? {
  if let code = config.country, let manual = ServerGeo.manual(address: geoAddress(config), countryCode: code) { return manual }
  return serverGeo[config.id]
 }
 /// Спрашивает страну только если её нет или кэш старше суток. Приватные
 /// адреса и имена без точки не запрашиваются вовсе.
 private func refreshGeo() {
  let now = Date().timeIntervalSince1970
  for config in configs {
   let address = geoAddress(config)
   guard config.country == nil, ServerGeoRules.isLookupAllowed(address) else { continue }
   if let cached = serverGeo[config.id], cached.address == address, ServerGeoRules.isFresh(cached, now: now) { continue }
   guard !geoInFlight.contains(config.id) else { continue }
   geoInFlight.insert(config.id)
   Task { [weak self] in
    let geo = await ServerGeoLookup.fetch(address)
    guard let self else { return }
    self.geoInFlight.remove(config.id)
    guard let geo, geo.address == address else { return }
    // Пока шёл запрос, запись могли изменить или удалить.
    guard self.configs.contains(where: { $0.id == config.id && self.geoAddress($0) == address }) else { return }
    self.serverGeo[config.id] = geo
    self.geoStore.save(self.serverGeo)
   }
  }
 }
 private func persistHistory(_ id: String, force: Bool = false) {
  let now = Date().timeIntervalSince1970
  if !force, let last = lastSaved[id], now - last < ServersModel.historySaveInterval { return }
  guard let state = states[id] else { return }
  if ServerHistoryStore.save(state.historySnapshot(now: now), id: id) { lastSaved[id] = now }
 }
 private func persistAll() { for config in configs { persistHistory(config.id, force: true) } }
 @Published var draftName = ""
 @Published var draftTarget = ""
 @Published var draftRole = "bot"
 @Published var draftIdentity = ""
 @Published var draftDomain = ""
 @Published var draftIP = ""
 /// Страна вручную: ISO-код, пусто — определяется автоматически.
 @Published var draftCountry = ""
 // Keep the on-disk user@host representation; expose separate editable endpoint fields.
 var draftUser: String {
  get { String(draftTarget.split(separator: "@", omittingEmptySubsequences: false).first ?? "") }
  set { draftTarget = newValue + "@" + draftHost }
 }
 var draftHost: String {
  get { String(draftTarget.split(separator: "@", omittingEmptySubsequences: false).dropFirst().joined(separator: "@")) }
  set { draftTarget = draftUser + "@" + newValue }
 }
 var canManage: Bool { snapshot != nil }
 private func apply(_ value: ServerConfigStore.Snapshot) {
  let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
  let old = Dictionary(uniqueKeysWithValues: configs.map { ($0.id, $0) })
  let new = Dictionary(uniqueKeysWithValues: value.configs.map { ($0.id, $0) })
  for id in Set(old.keys).union(new.keys) {
   let unchanged = old[id].flatMap { try? encoder.encode($0) } == new[id].flatMap { try? encoder.encode($0) }
   if !unchanged {
    requests.removeValue(forKey: id)?.forEach { $0.cancel() }
    generations[id] = new[id] == nil ? nil : UUID()
    inFlight.remove(id); hardwareInFlight.remove(id)
    states[id] = nil; selections[id] = nil
   }
  }
  snapshot = value; configs = value.configs; configError = nil
  if let selectedServerID, new[selectedServerID] == nil { self.selectedServerID = nil }
  restoreHistories()
  restoreGeo()
  geoStore.prune(keeping: Set(value.configs.map { $0.id }))
  refreshGeo()
 }
 func reload() {
  do { apply(try store.load()) }
  catch {
   requests.values.flatMap { $0 }.forEach { $0.cancel() }; requests = [:]
   snapshot = nil; configs = []; generations = [:]; selectedServerID = nil
   states = [:]; selections = [:]; inFlight = []; hardwareInFlight = []
   configError = (error as? LocalizedError)?.errorDescription ?? "Не удалось прочитать servers.json."
  }
 }
 func beginAdd() {
  editing = nil; draftPort = "22"; draftAuthentication = .key; draftPassword = ""
  draftName = ""; draftTarget = ""; draftRole = "bot"; draftIdentity = ""; draftDomain = ""; draftIP = ""; draftCountry = ""
  managementError = nil; adding = true
 }
 func beginEdit(_ config: ServerConfig) {
  editing = config; draftName = config.name; draftTarget = config.target; draftRole = config.role
  draftIdentity = config.identityFile ?? ""; draftDomain = config.domain ?? ""; draftIP = config.ipAddress ?? ""
  draftCountry = config.country ?? ""
  draftPort = String(config.port); draftAuthentication = config.authentication; draftPassword = ""
  managementError = nil; adding = true
 }
 func addServer() {
  guard let snapshot else { return }
  func optional(_ value: String) -> String? { value.isEmpty ? nil : value }
  var created: ServerConfig?
  do {
   let port = try ServerConfig.parsePort(draftPort)
   let replacesPassword = draftAuthentication == .password && !draftPassword.isEmpty
   let reference = draftAuthentication == .key ? nil : (replacesPassword ? UUID().uuidString : editing?.passwordReference)
   if draftAuthentication == .password && !replacesPassword {
    guard let old = editing, old.authentication == .password, old.target == draftTarget, old.port == port, reference != nil else { throw ServerCredentialError.missing }
   }
   let config = ServerConfig(id: editing?.id ?? UUID().uuidString, name: draftName, target: draftTarget, identityFile: draftAuthentication == .key ? optional(draftIdentity) : nil, role: draftRole, domain: optional(draftDomain), ipAddress: optional(draftIP), country: EgressLocation.validCountryCode(draftCountry.uppercased().trimmingCharacters(in: .whitespaces)), authentication: draftAuthentication, port: port, passwordReference: reference)
   _ = try config.sshArguments()
   if replacesPassword {
    try ServerPasswordStore.save(draftPassword, for: config, helper: ServerAskpass.helperPath); created = config
   }
   let updated = try editing == nil ? store.add(config, expected: snapshot) : store.update(config, expected: snapshot)
   apply(updated); selectedServerID = config.id; created = nil; managementError = nil
   // Only the old exact app-owned credential; never an SSH key or another server's entry.
   if let old = editing, old.passwordReference != nil, old.passwordReference != reference {
    do { try ServerPasswordStore.delete(old) }
    catch { managementError = "Настройки сохранены, но старый пароль diakitw не удалён из Связки ключей." }
   }
   draftPassword = ""; editing = nil; adding = false; refresh()
  } catch {
   if let created {
    // A failed readback may follow a committed rename. Never delete a referenced credential.
    if let current = try? store.load(), !current.configs.contains(where: { $0.passwordReference == created.passwordReference }) { try? ServerPasswordStore.delete(created) }
   }
   draftPassword = ""
   managementError = (error as? LocalizedError)?.errorDescription ?? "Проверьте user@host, порт 1–65535, роль и абсолютный путь ключа."
  }
 }
 func removeServer(_ config: ServerConfig) {
  guard let snapshot else { return }
  do {
   apply(try store.remove(id: config.id, expected: snapshot)); managementError = nil
   ServerHistoryStore.remove(config.id); lastSaved[config.id] = nil
   do { try ServerPasswordStore.delete(config) }
   catch { managementError = "Сервер удалён из мониторинга; его пароль diakitw не удалось удалить из Связки ключей." }
  }
  catch { managementError = (error as? LocalizedError)?.errorDescription ?? "Не удалось изменить servers.json." }
  removing = nil
 }
 /// Порядок списка задаёт владелец: стрелки в контекстном меню строки.
 func moveServer(_ config: ServerConfig, up: Bool) {
  guard let snapshot else { return }
  do {
   apply(try store.move(id: config.id, offset: up ? -1 : 1, expected: snapshot))
   managementError = nil
  }
  catch { managementError = (error as? LocalizedError)?.errorDescription ?? "Не удалось изменить servers.json." }
 }
 /// Перенос строки на позицию: перетаскивание мышью и стрелки меню зовут одно.
 func reorderServer(_ id: String, to index: Int) {
  guard let snapshot else { return }
  do {
   apply(try store.reorder(id: id, to: index, expected: snapshot))
   managementError = nil
  }
  catch { managementError = (error as? LocalizedError)?.errorDescription ?? "Не удалось изменить servers.json." }
 }
 func canMove(_ config: ServerConfig, up: Bool) -> Bool {
  guard let index = configs.firstIndex(where: { $0.id == config.id }) else { return false }
  return up ? index > 0 : index < configs.count - 1
 }
 func setVisible(_ value: Bool) {
  guard visible != value else { return }
  visible = value
  polling?.cancel(); polling = nil
  guard value else {
   if let activity { ProcessInfo.processInfo.endActivity(activity); self.activity = nil }
   persistAll()
   requests.values.flatMap { $0 }.forEach { $0.cancel() }; requests = [:]
   for id in generations.keys { generations[id] = UUID() }; inFlight = []; hardwareInFlight = []
   return
  }
  applyActivity()
  reload()
  startPolling()
 }
 /// До 30 с включительно опрос идёт по одному переиспользуемому SSH-соединению:
 /// новый handshake каждые 5–30 с и есть тот самый постоянный разрыв.
 var usesMultiplexing: Bool { refreshInterval <= 30 }
 func setInterval(_ value: Int) {
  guard ServersModel.intervalChoices.contains(value), value != refreshInterval else { return }
  refreshInterval = value
  UserDefaults.standard.set(value, forKey: "server.refreshInterval")
  if visible { startPolling() }
 }
 func setBackgroundCollecting(_ value: Bool) {
  guard value != backgroundCollecting else { return }
  backgroundCollecting = value
  UserDefaults.standard.set(value, forKey: "server.backgroundCollecting")
  applyActivity()
  if visible { startPolling() }
 }
 /// Активность окна важна только при выключенном постоянном сборе.
 func setAppActive(_ value: Bool) {
  guard appActive != value else { return }
  appActive = value
  applyActivity()
  if visible { startPolling() }
 }
 private func applyActivity() {
  let wanted = visible && backgroundCollecting
  if wanted {
   guard activity == nil else { return }
   // App Nap иначе растягивает интервал опроса до минут, и графики пустуют.
   activity = ProcessInfo.processInfo.beginActivity(
    options: [.userInitiatedAllowingIdleSystemSleep, .suddenTerminationDisabled, .automaticTerminationDisabled],
    reason: "Сбор истории загрузки серверов для графиков")
  } else if let activity {
   ProcessInfo.processInfo.endActivity(activity); self.activity = nil
  }
 }
 private func startPolling() {
  polling?.cancel(); polling = nil
  guard visible else { return }
  let interval = refreshInterval
  let continuous = backgroundCollecting
  polling = Task { [weak self] in
   while !Task.isCancelled {
    guard let self, self.visible else { return }
    guard continuous || self.appActive else { return }
    self.refresh()
    do { try await Task.sleep(for: .seconds(interval)) } catch { return }
   }
  }
 }
 func refresh() {
  guard visible else { return }
  refreshGeo()
  for config in configs where !hardwareInFlight.contains(config.id) && hardwareCache.needsRefresh(config, now: Date().timeIntervalSince1970) {
   guard let generation = generations[config.id] else { continue }
   hardwareInFlight.insert(config.id)
   let cancellation = ServerCancellation(); requests[config.id, default: []].append(cancellation)
   let controlPath = usesMultiplexing ? (try? ServerMultiplex.controlPath(for: config)) : nil
   Task {
    let result: Result<ServerTelemetry, ServerError> = await Task.detached(priority: .utility) {
     do { return ServerSampler.sample(config, probe: try ServerSampler.bundledProbe(), specs: true, controlPath: controlPath, cancellation: cancellation) }
     catch { return .failure(.probe) }
    }.value
    guard generations[config.id] == generation else {
     requests[config.id]?.removeAll { $0 === cancellation }
     // Флаг снимаем только у удалённой записи: у изменённой может уже идти
     // свой запрос, и чужое завершение не должно его «разоружать».
     if generations[config.id] == nil { hardwareInFlight.remove(config.id) }
     return
    }
    requests[config.id]?.removeAll { $0 === cancellation }
    hardwareCache.record(config, sample: try? result.get(), now: Date().timeIntervalSince1970)
    hardwareInFlight.remove(config.id)
   }
  }
  for config in configs where !inFlight.contains(config.id) {
   guard let generation = generations[config.id] else { continue }
   inFlight.insert(config.id)
   let cancellation = ServerCancellation(); requests[config.id, default: []].append(cancellation)
   let controlPath = usesMultiplexing ? (try? ServerMultiplex.controlPath(for: config)) : nil
   Task {
    let result: Result<ServerTelemetry, ServerError> = await Task.detached(priority: .utility) {
     do { return ServerSampler.sample(config, probe: try ServerSampler.bundledProbe(), controlPath: controlPath, cancellation: cancellation) }
     catch { return .failure(.probe) }
    }.value
    guard generations[config.id] == generation else {
     requests[config.id]?.removeAll { $0 === cancellation }
     if generations[config.id] == nil { inFlight.remove(config.id) }
     return
    }
    requests[config.id]?.removeAll { $0 === cancellation }
    var state = states[config.id] ?? ServerState(); state.accept(result); states[config.id] = state
    inFlight.remove(config.id)
    persistHistory(config.id)
    for alert in alertEngine.evaluate(serverID: config.id, name: config.name, result: result, settings: alertSettings) {
     ServerNotifier.shared.post(alert)
     lastAlert = alert.title + " · " + alert.body
    }
    if selections[config.id] == nil {
     selections[config.id] = UserDefaults.standard.string(forKey: "server.interface." + config.id) ?? state.lastSuccess?.preferredInterface
    }
   }
  }
 }
 func select(_ name: String, for id: String) { selections[id] = name; UserDefaults.standard.set(name, forKey: "server.interface." + id) }
 deinit { polling?.cancel(); if let activity { ProcessInfo.processInfo.endActivity(activity) }; requests.values.flatMap { $0 }.forEach { $0.cancel() } }
}

struct MacdirRootView: View {
 @ObservedObject var model: Model
 @StateObject private var servers = ServersModel()
 /// Последний выставленный масштаб. Хранится в UserDefaults, потому что
 /// раньше он сбрасывался при каждом изменении размера окна и смене раздела.
 @State private var zoom = MacdirRootView.storedZoom()
 /// true — масштаб подбирается под окно; false — владелец задал его вручную,
 /// и менять его без его команды нельзя.
 @State private var autoFit = UserDefaults.standard.object(forKey: "window.autoFit") as? Bool ?? true
 @State private var viewport = CGSize.zero

 static func storedZoom() -> Double {
  WindowZoom.clamp(UserDefaults.standard.object(forKey: "window.zoom") as? Double ?? 1)
 }

 private var editingText: Bool {
  NSApp.keyWindow?.firstResponder is NSTextView || NSApp.keyWindow?.firstResponder is NSTextField
 }
 private var shortcutsBlocked: Bool { servers.adding || servers.removing != nil }
 /// Design size used by «По размеру»: the panel is never stretched wider than
 /// this, so a 55 % zoom keeps the card proportions instead of inflating them.
 private var designSize: CGSize {
  servers.section == 1
   ? CGSize(width: servers.selectedServerID == nil ? 1440 : 1180, height: 780)
   : (servers.section == 2 ? CGSize(width: 1180, height: 780) : CGSize(width: 1180, height: 800))
 }
 private func remember(_ value: Double, autoFit: Bool) {
  let clamped = WindowZoom.clamp(value)
  guard clamped != zoom || self.autoFit != autoFit else { return }
  zoom = clamped
  self.autoFit = autoFit
  UserDefaults.standard.set(clamped, forKey: "window.zoom")
  UserDefaults.standard.set(autoFit, forKey: "window.autoFit")
 }
 private func fit() {
  remember(WindowZoom.fit(width: viewport.width, height: viewport.height,
                          minimumWidth: designSize.width, minimumHeight: designSize.height),
           autoFit: true)
 }
 /// Пересчёт только в режиме «по размеру»: ручной масштаб не трогаем.
 private func fitIfNeeded() { if autoFit { fit() } }
 private func resize(_ size: CGSize) { viewport = size; fitIfNeeded() }
 private func step(_ direction: Int) {
  guard !editingText, !shortcutsBlocked else { return }
  remember(WindowZoom.step(zoom, direction: direction), autoFit: false)
 }
 private func resetZoom() {
  guard !editingText, !shortcutsBlocked else { return }
  remember(1, autoFit: false)
 }
 private var zoomToolbar: some View {
  HStack(spacing: 6) {
   Button("−") { step(-1) }.keyboardShortcut("-", modifiers: .command)
    .accessibilityLabel("Уменьшить масштаб")
   Button("\(Int((zoom * 100).rounded())) %") { resetZoom() }
    .accessibilityLabel("Сброс масштаба до 100 %")
   Button("+") { step(1) }.keyboardShortcut("+", modifiers: .command)
    .accessibilityLabel("Увеличить масштаб")
   Button("+") { step(1) }.keyboardShortcut("=", modifiers: .command).hidden()
   Button("100 %") { resetZoom() }.keyboardShortcut("0", modifiers: .command).hidden()
   Button("−") { step(-1) }.keyboardShortcut("-", modifiers: .control).hidden()
   Button("+") { step(1) }.keyboardShortcut("+", modifiers: .control).hidden()
   Button("+") { step(1) }.keyboardShortcut("=", modifiers: .control).hidden()
   Button("100 %") { resetZoom() }.keyboardShortcut("0", modifiers: .control).hidden()
   Button("По размеру") { fit() }
  }.buttonStyle(.bordered).controlSize(.small)
   .disabled(shortcutsBlocked)
   .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 12).padding(.vertical, 5)
 }
 var body: some View {
  VStack(spacing: 0) {
   zoomToolbar
   GeometryReader { geometry in
    VStack(spacing: 0) {
     Picker("Раздел", selection: $servers.section) {
      Text("Этот Mac").tag(0); Text("Серверы").tag(1); Text("Устройства в сети").tag(2)
     }
      .pickerStyle(.segmented).frame(width: 300).padding(.top, 12)
     if servers.section == 0 { ContentView(model: model) }
     else if servers.section == 2 { LANPanel().frame(minWidth: 1060, minHeight: 740).frame(maxWidth: 1440, alignment: .top) }
     else { ServerPanel(model: servers).frame(minWidth: 1060, minHeight: 740).frame(maxWidth: 1440, alignment: .top) }
    }
    .frame(width: geometry.size.width / CGFloat(zoom), height: geometry.size.height / CGFloat(zoom), alignment: .top)
    .scaleEffect(CGFloat(zoom), anchor: .topLeading)
    .frame(width: geometry.size.width, height: geometry.size.height, alignment: .topLeading)
    .onAppear { resize(geometry.size) }
    .onChange(of: geometry.size) { _, size in resize(size) }
   }
  }
  .tint(.cyan).controlSize(.large)
  .onChange(of: servers.section) { _, _ in fitIfNeeded() }
  .onChange(of: servers.selectedServerID) { _, _ in fitIfNeeded() }
  .onReceive(NotificationCenter.default.publisher(for: NSWindow.didChangeScreenNotification)) { _ in fitIfNeeded() }
  // Опрос идёт всё время, пока приложение запущено: смена раздела, потеря
  // фокуса и свёрнутое окно историю не обрывают, если включён сбор в фоне.
  .onAppear { servers.setVisible(true) }
  .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in servers.setAppActive(true) }
  .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in servers.setAppActive(false) }
  .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in servers.setVisible(false) }
 }
}

private func measuredGiB(_ value: Double?) -> String {
 MetricPresentation.number(value.map { $0 / 1_073_741_824 }) + " GiB"
}
private func measuredPair(_ used: Double?, _ total: Double?) -> String {
 MetricPresentation.number(used.map { $0 / 1_073_741_824 }) + " из " + measuredGiB(total)
}
private func measuredPercent(_ used: Double?, _ total: Double?) -> String {
 guard let used, let total, used.isFinite, total.isFinite,
       used >= 0, total > 0, used <= total else { return "Н/Д" }
 return MetricPresentation.percent(used / total * 100)
}
private func serverTime(_ epoch: Double?) -> String {
 guard let epoch, epoch.isFinite, epoch >= 0, epoch < 253402300799 else { return "Н/Д" }
 let formatter = DateFormatter(); formatter.locale = Locale(identifier: "ru_RU"); formatter.timeZone = TimeZone(identifier: "Europe/Moscow"); formatter.dateFormat = "dd.MM.yyyy HH:mm:ss 'МСК'"
 return formatter.string(from: Date(timeIntervalSince1970: epoch))
}

/// Перетаскивание строки списка: цель — индекс строки, на которую отпустили.
/// Порядок пишется один раз, при отпускании, а не на каждом проходе курсора.
private struct ServerRowDrop: DropDelegate {
 let index: Int
 @Binding var dragged: String?
 let move: (String, Int) -> Void
 func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
 func performDrop(info: DropInfo) -> Bool {
  guard let id = dragged else { return false }
  dragged = nil
  // Делегат приёма не изолирован на главном потоке, поэтому запись порядка
  // уходит в main: иначе Swift не даёт трогать состояние окна.
  let target = index
  DispatchQueue.main.async { move(id, target) }
  return true
 }
}

/// Одна строка о состоянии сервера: давность ответа, тренд диска, сбои.
private func fleetStatusLine(state: ServerState, now: Double) -> String {
 var parts: [String] = ["ответ " + state.lastAnswerText(now: now)]
 if let trend = state.diskTrendPerDay {
  parts.append("диск " + (trend >= 0 ? "+" : "−") + gibText(abs(trend)) + "/сут")
 }
 if state.failuresToday > 0 { parts.append("сбоев \(state.failuresToday)") }
 if state.rebootsToday > 0 { parts.append("перезагрузок \(state.rebootsToday)") }
 return parts.joined(separator: " · ")
}

/// Адрес с портом и страной. Собирается отдельной функцией, иначе SwiftUI
/// не успевает вывести тип длинного выражения внутри Text.
private func addressWithCountry(_ base: String, _ geo: ServerGeo?) -> String {
 guard let label = geo?.label else { return base }
 return base + " " + label
}

private func gibText(_ bytes: Double) -> String {
 let gib = bytes / 1_073_741_824
 if gib >= 1 { return String(format: "%.1f ГБ", gib) }
 return String(format: "%.0f МБ", bytes / 1_048_576)
}


/// Левый список парка: вынесен из основного тела, иначе SwiftUI не успевает
/// вывести тип огромного выражения и сборка падает на type-check.
private struct ServerTreePanel: View {
 @ObservedObject var model: ServersModel
 @Binding var expanded: Bool
 let now: Double
 @State private var dragged: String?

 var body: some View {
  VStack(alignment: .leading, spacing: 9) {
   Text("Серверы · \(model.configs.count) / 16").font(.headline)
   allServers
   DisclosureGroup("Подключения", isExpanded: $expanded) {
    ForEach(Array(model.configs.enumerated()), id: \.element.id) { index, config in
     connectionRow(config)
      .onDrag {
       dragged = config.id
       return NSItemProvider(object: config.id as NSString)
      }
      .onDrop(of: [.text], delegate: ServerRowDrop(index: index, dragged: $dragged) { id, target in
       model.reorderServer(id, to: target)
      })
    }
   }
   if model.configs.isEmpty {
    Text("Добавьте сервер с готовым SSH-доступом.").font(.caption).foregroundStyle(.secondary)
   }
  }
  .padding(12).frame(width: 235, alignment: .topLeading)
  .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
 }

 private var allServers: some View {
  let selected = model.selectedServerID == nil
  let tint: Color = selected ? .green : .secondary
  let traits: AccessibilityTraits = selected ? .isSelected : []
  return Button { model.selectedServerID = nil } label: {
   Label("Все серверы", systemImage: "square.stack.3d.up")
    .frame(maxWidth: .infinity, alignment: .leading)
  }
  .buttonStyle(.bordered)
  .tint(tint)
  .accessibilityAddTraits(traits)
 }

 private func connectionRow(_ config: ServerConfig) -> some View {
  let state = model.states[config.id] ?? ServerState()
  let online = state.current(now: now) != nil
  let dot: Color = online ? .green : .orange
  let selected = model.selectedServerID == config.id
  let tint: Color = selected ? .green : .secondary
  let traits: AccessibilityTraits = selected ? .isSelected : []
  let line = addressWithCountry(config.headerAddress + ":" + String(config.port), model.displayGeo(config))
  return Button { model.selectedServerID = config.id } label: {
   HStack(spacing: 7) {
    Circle().fill(dot).frame(width: 8, height: 8)
    VStack(alignment: .leading, spacing: 2) {
     Text(config.name).lineLimit(1)
     Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    }
    Spacer(minLength: 0)
   }.frame(maxWidth: .infinity, alignment: .leading)
  }
  .buttonStyle(.bordered)
  .tint(tint)
  .accessibilityAddTraits(traits)
  .contextMenu {
   Button("Переместить выше") { model.moveServer(config, up: true) }
    .disabled(!model.canMove(config, up: true))
   Button("Переместить ниже") { model.moveServer(config, up: false) }
    .disabled(!model.canMove(config, up: false))
  }
 }
}

struct ServerPanel: View {
 @ObservedObject var model: ServersModel
 @State private var treeExpanded = true
 @State private var historyRange: ServerHistoryRange = .fiveMinutes
 var body: some View {
  ScrollView {
   VStack(alignment: .leading, spacing: 14) {
    HStack {
     Label("Серверы", systemImage: "server.rack").font(.largeTitle.bold()).fixedSize()
     Spacer()
     Text("SSH · только чтение").foregroundStyle(.secondary)
     HStack(spacing: 4) {
      Text("Опрос").font(.caption).foregroundStyle(.secondary).fixedSize()
      ForEach(ServersModel.intervalChoices, id: \.self) { seconds in
       ModeChip(title: "\(seconds) с", isOn: model.refreshInterval == seconds) { model.setInterval(seconds) }
        .fixedSize()
      }
     }
     .help("Интервал опроса SSH. При 5–30 с соединение не пересоздаётся: опрос идёт по одному keep-alive-каналу")
     ModeChip(title: "В фоне", systemImage: "arrow.triangle.2.circlepath", isOn: model.backgroundCollecting) {
      model.setBackgroundCollecting(!model.backgroundCollecting)
     }
     .help("Собирать данные постоянно, в том числе когда окно неактивно: без разрывов на графиках")
     ModeChip(title: "Оповещения", systemImage: model.alertsOn ? "bell.badge" : "bell.slash", isOn: model.alertsOn) {
      model.requestNotifications(); model.alertsSheet = true
     }
     .help("Пороги: сервер не отвечает, перегрузка процессора, мало места на диске")
     Button("Добавить сервер") { model.beginAdd() }.disabled(!model.canManage || model.configs.count >= 16)
     ModeChip(title: "Экспорт CSV", systemImage: "square.and.arrow.up", isOn: false) {
      model.exportHistory(historyRange)
     }
     .help("Сохранить историю всех серверов в CSV за выбранный период")
     Button("Обновить") { model.reload(); model.refresh() }
     Menu {
      ForEach(ServerCardStyle.allCases) { style in
       Button {
        model.setCardStyle(style)
       } label: {
        Text((model.cardStyle == style ? "✓ " : "   ") + style.title + " — " + style.hint)
       }
      }
     } label: {
      Label(model.cardStyle.title, systemImage: "square.grid.2x2")
       .labelStyle(.titleAndIcon)
     }
     .menuStyle(.borderlessButton).fixedSize()
     .help("Вид карточки сервера: приборы, плитки, кольца, строка, стрелки, чипы. Выбор сохраняется и применяется к парку.")
    }
    if let error = model.configError { Text(error).foregroundStyle(.orange).textSelection(.enabled) }
    if let error = model.managementError, !model.adding { Text(error).foregroundStyle(.orange) }
    if let status = model.exportStatus { Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }
    if let alert = model.lastAlert { Text("Последнее оповещение: " + alert).font(.caption).foregroundStyle(.orange).lineLimit(2) }
    TimelineView(.periodic(from: .now, by: 1)) { context in
     ServerWorkspace(model: model, treeExpanded: $treeExpanded, historyRange: $historyRange, now: context.date.timeIntervalSince1970)
    }
    Text("CPU: дельта за 1 с по всем ядрам · RAM: MemTotal − MemAvailable · диск: / · трафик одного интерфейса, без суммы мостов. Старше 90 с — Н/Д. Опрос идёт и в фоне: история копится, пока приложение запущено, даже если окно свёрнуто или открыт другой раздел.")
     .font(.caption).foregroundStyle(.secondary)
   }.padding(22)
  }
  .sheet(isPresented: $model.adding) { ServerAddSheet(model: model) }
  .sheet(isPresented: $model.alertsSheet) { ServerAlertSettingsSheet(model: model) }
  .alert("Удалить из мониторинга?", isPresented: Binding(get: { model.removing != nil }, set: { if !$0 { model.removing = nil } }), presenting: model.removing) { config in
   Button("Отмена", role: .cancel) { model.removing = nil }.keyboardShortcut(.cancelAction)
   Button("Удалить из мониторинга", role: .destructive) { model.removeServer(config) }
  } message: { config in
   Text("\(config.name) · \(config.target)\nТолько из локального мониторинга. Сервер, службы, SSH-ключи, config и known_hosts не изменяются. Сохранённый пароль только этой записи diakitw будет удалён из Связки ключей. SSH-запрос отменяется.")
  }
 }
}

/// Правая область: выбранный сервер или весь парк. Отдельный View: внутри
/// TimelineView иначе не выводится тип всего экрана и сборка падает.
private struct ServerWorkspace: View {
 @ObservedObject var model: ServersModel
 @Binding var treeExpanded: Bool
 @Binding var historyRange: ServerHistoryRange
 let now: Double

 var body: some View {
   HStack(alignment: .top, spacing: 14) {
    ServerTreePanel(model: model, expanded: $treeExpanded, now: now)
    VStack(alignment: .leading, spacing: 7) {
     if let id = model.selectedServerID, let config = model.configs.first(where: { $0.id == id }) {
      HStack {
       Text("Выбранное подключение").font(.headline)
       Spacer()
       historyPicker
       Button("Изменить") { model.beginEdit(config) }
       Button("Удалить из мониторинга", role: .destructive) { model.removing = config }
      }
      ServerHostPanel(config: config, state: model.states[config.id] ?? ServerState(), geo: model.displayGeo(config), hardware: model.hardwareCache.snapshot(config), hardwareLabel: model.hardwareCache.label(config, now: now), now: now, busy: model.inFlight.contains(config.id), interval: model.refreshInterval, range: historyRange, selection: Binding(get: { model.selections[config.id] ?? "" }, set: { model.select($0, for: config.id) }))
     } else {
      HStack {
       Text("Все серверы").font(.title2.bold())
       Spacer()
       historyPicker
       Text("На связи: \(model.configs.filter { model.states[$0.id]?.current(now: now) != nil }.count) / \(model.configs.count)").font(.caption).foregroundStyle(.secondary)
      }
      ForEach(model.configs) { config in
       ServerFleetCard(style: model.cardStyle, busy: model.inFlight.contains(config.id), config: config, state: model.states[config.id] ?? ServerState(), geo: model.displayGeo(config), hardware: model.hardwareCache.snapshot(config), now: now, range: historyRange) {
        model.selectedServerID = config.id
       }
      }
      if model.configs.isEmpty { Text("Сохранённых подключений пока нет. Нажмите «Добавить сервер».").foregroundStyle(.secondary) }
      Text("Показатели каждого сервера отдельно; проценты разных машин не складываются.").font(.caption).foregroundStyle(.secondary)
     }
    }.frame(maxWidth: .infinity, alignment: .topLeading)
   }
 }

 private var historyPicker: some View {
  HStack(spacing: 4) {
   ForEach(ServerHistoryRange.allCases, id: \.self) { value in
    ModeChip(title: value.label, isOn: historyRange == value) { historyRange = value }
   }
  }.accessibilityLabel("Период истории")
 }
}

private struct ServerFleetRow: View {
 let config: ServerConfig
 let state: ServerState
 var geo: ServerGeo? = nil
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let sample = state.current(now: now)
  let live = sample != nil
  let statusText = live ? "На связи" : (state.error?.rawValue ?? "Нет свежих данных")
  let statusColor: Color = live ? .green : .orange
  let address = addressWithCountry(config.target + ":" + String(config.port), geo)
  let detail = fleetStatusLine(state: state, now: now)
  Button(action: open) {
   VStack(alignment: .leading, spacing: 5) {
    HStack(spacing: 6) {
     VStack(alignment: .leading, spacing: 1) {
      Text(config.name).font(.subheadline.weight(.semibold)).lineLimit(1)
      Text(address).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
      Text(detail).font(.caption2.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
     }.frame(maxWidth: .infinity, alignment: .leading)
     Text(statusText)
      .font(.caption).foregroundStyle(statusColor).lineLimit(1)
     Image(systemName: "chevron.right").foregroundStyle(.secondary)
    }
    GeometryReader { geometry in
     let side = min(66, max(58, (geometry.size.width - 40) / 15))
     let interface = sample?.preferredInterface
     let traffic = state.traffic(for: interface, in: range, now: now)
     let rxPeaks = traffic.compactMap { $0?.received }
     let txPeaks = traffic.compactMap { $0?.sent }
     let peaks = rxPeaks + txPeaks
     // Fixed 10 MiB/s made ordinary traffic sit on zero; the dial is relative
     // to the visible peak, the absolute value is printed under it.
     let trafficMax = max(65_536, peaks.max() ?? 0)
     let rx = sample?.network.first(where: { $0.name == interface })?.rx
     let tx = sample?.network.first(where: { $0.name == interface })?.tx
     // Ядра и полные объёмы приходят суточным замером, в живом сэмпле их нет:
     // без подстановки на приборах было «ядер: Н/Д» и пустые знаменатели.
     let cores = sample?.cpuCount ?? hardware?.cpuCount
     let memoryTotal = sample?.memoryTotal ?? hardware?.memoryTotal
     let diskTotal = sample?.diskTotal ?? hardware?.diskTotal
     HStack(spacing: 8) {
      fleetGauge("CPU", MetricPresentation.percent(sample?.cpuPercent), GaugeScale.fraction(sample?.cpuPercent, maximum: 100), side: side, detail: coreCount(cores))
      fleetGauge("RAM", measuredPercent(sample?.memoryUsed, memoryTotal), GaugeScale.fraction(sample?.memoryUsed, maximum: memoryTotal), side: side, detail: gibPair(sample?.memoryUsed, memoryTotal))
      fleetGauge("SWAP", measuredPercent(sample?.swapUsed, sample?.swapTotal), GaugeScale.fraction(sample?.swapUsed, maximum: sample?.swapTotal), side: side, detail: gibPair(sample?.swapUsed, sample?.swapTotal))
      fleetGauge("Диск /", measuredPercent(sample?.diskUsed, diskTotal), GaugeScale.fraction(sample?.diskUsed, maximum: diskTotal), side: side, detail: gibPair(sample?.diskUsed, diskTotal))
      fleetGauge("Приём ↓", shortRate(rx), GaugeScale.fraction(rx, maximum: trafficMax), side: side, direction: InstrumentTheme.lime, detail: "макс " + shortRate(rxPeaks.max()))
      fleetGauge("Отдача ↑", shortRate(tx), GaugeScale.fraction(tx, maximum: trafficMax), side: side, direction: InstrumentTheme.cyan, detail: "макс " + shortRate(txPeaks.max()))
      Spacer(minLength: 14)
      ServerLoadActivity(state: state, sample: sample, now: now, range: range, compact: true)
       .frame(maxWidth: .infinity).frame(height: side)
      ServerNetworkActivity(state: state, sample: sample, now: now, range: range, compact: true)
       .frame(maxWidth: .infinity).frame(height: side)
     }.frame(maxWidth: .infinity, alignment: .leading)
    }.frame(height: 84)
   }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
  }.buttonStyle(.plain).accessibilityLabel(config.name + ", " + (sample == nil ? "Нет свежих данных" : "На связи"))
 }
 private func fleetGauge(_ title: String, _ value: String, _ fraction: Double?, side: CGFloat,
                         direction: Color? = nil, detail: String? = nil) -> some View {
  // Разложено на части: одной строкой компилятор не выводит тип за разумное время.
  let dial = NeedleGauge(fraction: fraction, neutral: direction != nil, tickLabels: [],
                         directionColor: direction ?? InstrumentTheme.lime,
                         gutter: 8, needleBase: 8, thinArc: true)
   .frame(height: side * 0.46)
  return VStack(spacing: 0) {
   dial
   Text(title).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
   Text(value).font(.system(size: direction == nil ? 13 : 11, weight: .semibold, design: .rounded))
    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
   Text(detail ?? " ").font(.system(size: 8, weight: .medium, design: .monospaced))
    .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.65)
  }.frame(width: side, height: side).fixedSize()
   .background(InstrumentTheme.panel, in: RoundedRectangle(cornerRadius: 9))
   .accessibilityElement(children: .ignore).accessibilityLabel(title + ": " + value + (detail.map { ", " + $0 } ?? ""))
 }
 /// Short byte rate for the mini dials: "2.6 К/с", not "2.6 KiB/с".
 private func shortRate(_ value: Double?) -> String {
  let presentation = NetworkPresentation(value)
  guard presentation.available else { return "Н/Д" }
  return presentation.displayNumber + " " + (presentation.unit == "MiB" ? "М/с" : "К/с")
 }
 /// Same denominators as the detail cards: used/total in GiB, cores for CPU.
 private func gibPair(_ used: Double?, _ total: Double?) -> String {
  guard let used, let total, used.isFinite, total.isFinite, used >= 0, total >= 0, used <= total else { return "Н/Д" }
  return String(format: "%.1f/%.1fG", used / 1_073_741_824, total / 1_073_741_824)
 }
 private func coreCount(_ count: Double?) -> String {
  guard let raw = count, raw.isFinite, raw >= 1 else { return "ядра: Н/Д" }
  let count = Int(raw.rounded())
  let word = (count % 10 == 1 && count % 100 != 11) ? "ядро"
   : (([2, 3, 4].contains(count % 10) && ![12, 13, 14].contains(count % 100)) ? "ядра" : "ядер")
  return String(count) + " " + word
 }
}


/// Показатели одной строки парка: один раз читаем замер и отдаём всем видам.
private struct FleetMetrics {
 let sample: ServerTelemetry?
 let cpu: Double?
 let memoryUsed: Double?, memoryTotal: Double?
 let swapUsed: Double?, swapTotal: Double?
 let diskUsed: Double?, diskTotal: Double?
 let cores: Double?
 let rx: Double?, tx: Double?
 let peakRX: Double?, peakTX: Double?
 init(state: ServerState, hardware: ServerTelemetry?, now: Double, range: ServerHistoryRange) {
  let sample = state.current(now: now)
  let interface = sample?.preferredInterface
  self.sample = sample
  cpu = sample?.cpuPercent
  memoryUsed = sample?.memoryUsed
  memoryTotal = sample?.memoryTotal ?? hardware?.memoryTotal
  swapUsed = sample?.swapUsed
  swapTotal = sample?.swapTotal
  diskUsed = sample?.diskUsed
  diskTotal = sample?.diskTotal ?? hardware?.diskTotal
  cores = sample?.cpuCount ?? hardware?.cpuCount
  rx = sample?.network.first(where: { $0.name == interface })?.rx
  tx = sample?.network.first(where: { $0.name == interface })?.tx
  let traffic = state.traffic(for: interface, in: range, now: now).compactMap { $0 }
  peakRX = traffic.compactMap { $0.received }.max()
  peakTX = traffic.compactMap { $0.sent }.max()
 }
}

/// Заголовок карточки: имя, адрес со страной, давность ответа и статус.
private struct FleetCardHeader: View {
 let name: String
 let address: String
 let detail: String
 let live: Bool
 var body: some View {
  HStack(spacing: 6) {
   Circle().fill(live ? Color.green : Color.orange).frame(width: 7, height: 7)
   Text(name).font(.subheadline.weight(.semibold)).lineLimit(1)
   Text(address).font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
   Spacer(minLength: 6)
   Text(detail).font(.system(size: 9.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
   Text(live ? "На связи" : "Нет данных")
    .font(.caption2).foregroundStyle(live ? Color.green : Color.orange).lineLimit(1)
   Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(.secondary)
  }
 }
}

private func fleetRateText(_ value: Double?) -> String {
 guard let value, value.isFinite, value >= 0 else { return "Н/Д" }
 let presentation = NetworkPresentation(value)
 guard presentation.available else { return "Н/Д" }
 return presentation.displayNumber + " " + (presentation.unit == "MiB" ? "М/с" : "К/с")
}

private func fleetPairText(_ used: Double?, _ total: Double?) -> String {
 guard let used, let total, used.isFinite, total.isFinite, used >= 0, total > 0, used <= total else { return "Н/Д" }
 return String(format: "%.1f/%.1fG", used / 1_073_741_824, total / 1_073_741_824)
}

private func fleetCoresText(_ count: Double?) -> String {
 guard let raw = count, raw.isFinite, raw >= 1 else { return "ядра: Н/Д" }
 let count = Int(raw.rounded())
 let word = (count % 10 == 1 && count % 100 != 11) ? "ядро"
  : (([2, 3, 4].contains(count % 10) && ![12, 13, 14].contains(count % 100)) ? "ядра" : "ядер")
 return String(count) + " " + word
}

/// Плитка: название, крупное значение, объём и тонкая полоса заполнения.
private struct FleetTile: View {
 let title: String
 let value: String
 let detail: String
 let fraction: Double?
 let color: Color
 var body: some View {
  VStack(alignment: .leading, spacing: 1) {
   Text(title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
   Text(value).font(.system(size: 15, weight: .semibold, design: .rounded))
    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
   Text(detail).font(.system(size: 8.5, design: .monospaced)).foregroundStyle(.secondary)
    .lineLimit(1).minimumScaleFactor(0.7)
   FleetBar(fraction: fraction, color: color)
  }
  .frame(width: 76, alignment: .leading)
  .padding(.horizontal, 5).padding(.vertical, 4)
  .background(InstrumentTheme.panel, in: RoundedRectangle(cornerRadius: 7))
 }
}

private struct FleetBar: View {
 let fraction: Double?
 let color: Color
 var body: some View {
  GeometryReader { geometry in
   ZStack(alignment: .leading) {
    Capsule().fill(Color.white.opacity(0.07))
    Capsule().fill(color)
     .frame(width: max(1, geometry.size.width * min(1, max(0, fraction ?? 0))))
   }
  }.frame(height: 3)
 }
}

/// Кольцо: доля заполнения и процент внутри — без стрелки и широкой дуги.
private struct FleetRing: View {
 let fraction: Double?
 let value: String
 let title: String
 let detail: String
 var body: some View {
  VStack(spacing: 1) {
   ZStack {
    Circle().stroke(Color.white.opacity(0.08), lineWidth: 4)
    Circle().trim(from: 0, to: min(1, max(0, fraction ?? 0)))
     .stroke(InstrumentTheme.lime, style: StrokeStyle(lineWidth: 4, lineCap: .round))
     .rotationEffect(.degrees(-90))
    Text(fraction == nil ? "—" : String(Int((fraction! * 100).rounded())))
     .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
   }.frame(width: 38, height: 38)
   Text(title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
   Text(detail).font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary)
    .lineLimit(1).minimumScaleFactor(0.7)
  }.frame(width: 58)
 }
}

/// Узкая дуга со контрастной стрелкой: значение под прибором крупным шрифтом.
private struct FleetDial: View {
 let fraction: Double?
 let value: String
 let title: String
 let detail: String
 let color: Color
 var body: some View {
  VStack(spacing: 0) {
   Canvas { context, size in
    let center = CGPoint(x: size.width / 2, y: size.height * 0.86)
    let radius = min(size.width, size.height * 1.2) / 2 - 3
    let start = Angle.degrees(200), end = Angle.degrees(340)
    var base = Path()
    base.addArc(center: center, radius: radius, startAngle: start, endAngle: end, clockwise: false)
    context.stroke(base, with: .color(Color.white.opacity(0.10)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    let share = min(1, max(0, fraction ?? 0))
    var filled = Path()
    filled.addArc(center: center, radius: radius, startAngle: start,
                  endAngle: Angle.degrees(200 + 140 * share), clockwise: false)
    if share > 0.001 {
     context.stroke(filled, with: .color(color), style: StrokeStyle(lineWidth: 3, lineCap: .round))
    }
    // Стрелка: белая, толще дуги, с цветной осью — видна на тёмном фоне.
    let angle = (200 + 140 * share) * Double.pi / 180
    let tip = CGPoint(x: center.x + (radius - 5) * cos(angle), y: center.y + (radius - 5) * sin(angle))
    let tail = CGPoint(x: center.x - 5 * cos(angle), y: center.y - 5 * sin(angle))
    var needle = Path(); needle.move(to: tail); needle.addLine(to: tip)
    context.stroke(needle, with: .color(Color(red: 0.95, green: 0.97, blue: 1.0)),
                   style: StrokeStyle(lineWidth: 2.6, lineCap: .round))
    context.fill(Path(ellipseIn: CGRect(x: center.x - 3, y: center.y - 3, width: 6, height: 6)), with: .color(color))
   }.frame(height: 34)
   Text(title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
   Text(value).font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().lineLimit(1)
   Text(detail).font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary)
    .lineLimit(1).minimumScaleFactor(0.7)
  }.frame(width: 74)
 }
}

/// Спарклайн для плотной строки: без осей и заголовка, только форма сигнала.
private struct FleetSpark: View {
 let values: [Double?]
 let secondary: [Double?]
 let color: Color
 let secondColor: Color
 var body: some View {
  Canvas { context, size in
   func line(_ series: [Double?], _ tint: Color) {
    let points = series.enumerated().compactMap { index, raw -> CGPoint? in
     guard let raw, raw.isFinite else { return nil }
     let step = series.count > 1 ? size.width / CGFloat(series.count - 1) : size.width
     return CGPoint(x: CGFloat(index) * step, y: size.height - CGFloat(min(1, max(0, raw))) * (size.height - 2) - 1)
    }
    guard points.count > 1 else { return }
    var path = Path(); path.move(to: points[0])
    for point in points.dropFirst() { path.addLine(to: point) }
    context.stroke(path, with: .color(tint), style: StrokeStyle(lineWidth: 1.3, lineJoin: .round))
   }
   line(values, color)
   line(secondary, secondColor)
  }
 }
}

/// Строка парка в выбранном виде. Данные и заголовок одинаковы, различается
/// только раскладка, поэтому переключение вида не сбрасывает историю.
private struct ServerFleetCard: View {
 let style: ServerCardStyle
 /// Идёт запрос по этому серверу: видно, какие строки реально обновляются.
 let busy: Bool
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void

 var body: some View {
  card.overlay(alignment: .topTrailing) {
   if busy {
    ProgressView().controlSize(.mini).scaleEffect(0.7, anchor: .topTrailing)
     .padding(.top, 5).padding(.trailing, 6)
     .accessibilityLabel("Идёт опрос сервера")
   }
  }
 }
 @ViewBuilder private var card: some View {
  switch style {
  case .gauges:
   ServerFleetRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  case .tiles:
   FleetTilesRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  case .rings:
   FleetRingsRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  case .rows:
   FleetRowsRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  case .needles:
   FleetNeedlesRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  case .chips:
   FleetChipsRow(config: config, state: state, geo: geo, hardware: hardware, now: now, range: range, open: open)
  }
 }
}

private struct FleetTilesRow: View {
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let m = FleetMetrics(state: state, hardware: hardware, now: now, range: range)
  let sample = m.sample
  Button(action: open) {
   VStack(alignment: .leading, spacing: 5) {
    FleetCardHeader(name: config.name, address: addressWithCountry(config.target + ":" + String(config.port), geo),
                    detail: fleetStatusLine(state: state, now: now), live: sample != nil)
    HStack(spacing: 6) {
     FleetTile(title: "CPU", value: MetricPresentation.percent(m.cpu), detail: fleetCoresText(m.cores),
               fraction: GaugeScale.fraction(m.cpu, maximum: 100), color: InstrumentTheme.lime)
     FleetTile(title: "RAM", value: measuredPercent(m.memoryUsed, m.memoryTotal), detail: fleetPairText(m.memoryUsed, m.memoryTotal),
               fraction: GaugeScale.fraction(m.memoryUsed, maximum: m.memoryTotal), color: InstrumentTheme.lime)
     FleetTile(title: "SWAP", value: measuredPercent(m.swapUsed, m.swapTotal), detail: fleetPairText(m.swapUsed, m.swapTotal),
               fraction: GaugeScale.fraction(m.swapUsed, maximum: m.swapTotal), color: InstrumentTheme.lime)
     FleetTile(title: "Диск /", value: measuredPercent(m.diskUsed, m.diskTotal), detail: fleetPairText(m.diskUsed, m.diskTotal),
               fraction: GaugeScale.fraction(m.diskUsed, maximum: m.diskTotal), color: InstrumentTheme.lime)
     FleetTile(title: "Приём ↓", value: fleetRateText(m.rx), detail: "макс " + fleetRateText(m.peakRX),
               fraction: nil, color: InstrumentTheme.lime)
     FleetTile(title: "Отдача ↑", value: fleetRateText(m.tx), detail: "макс " + fleetRateText(m.peakTX),
               fraction: nil, color: InstrumentTheme.cyan)
     Spacer(minLength: 8)
     ServerLoadActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 56)
     ServerNetworkActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 56)
    }
   }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
  }.buttonStyle(.plain)
 }
}

private struct FleetRingsRow: View {
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let m = FleetMetrics(state: state, hardware: hardware, now: now, range: range)
  let sample = m.sample
  Button(action: open) {
   VStack(alignment: .leading, spacing: 5) {
    FleetCardHeader(name: config.name, address: addressWithCountry(config.target + ":" + String(config.port), geo),
                    detail: fleetStatusLine(state: state, now: now), live: sample != nil)
    HStack(spacing: 6) {
     FleetRing(fraction: GaugeScale.fraction(m.cpu, maximum: 100), value: MetricPresentation.percent(m.cpu),
               title: "CPU", detail: fleetCoresText(m.cores))
     FleetRing(fraction: GaugeScale.fraction(m.memoryUsed, maximum: m.memoryTotal), value: measuredPercent(m.memoryUsed, m.memoryTotal),
               title: "RAM", detail: fleetPairText(m.memoryUsed, m.memoryTotal))
     FleetRing(fraction: GaugeScale.fraction(m.swapUsed, maximum: m.swapTotal), value: measuredPercent(m.swapUsed, m.swapTotal),
               title: "SWAP", detail: fleetPairText(m.swapUsed, m.swapTotal))
     FleetRing(fraction: GaugeScale.fraction(m.diskUsed, maximum: m.diskTotal), value: measuredPercent(m.diskUsed, m.diskTotal),
               title: "Диск /", detail: fleetPairText(m.diskUsed, m.diskTotal))
     VStack(spacing: 1) {
      Text("↓" + fleetRateText(m.rx)).font(.system(size: 11, weight: .semibold, design: .rounded))
       .foregroundStyle(InstrumentTheme.lime).lineLimit(1)
      Text("↑" + fleetRateText(m.tx)).font(.system(size: 11, weight: .semibold, design: .rounded))
       .foregroundStyle(InstrumentTheme.cyan).lineLimit(1)
      Text("макс " + fleetRateText(m.peakRX) + " / " + fleetRateText(m.peakTX))
       .font(.system(size: 8, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
     }.frame(width: 96)
     Spacer(minLength: 8)
     ServerLoadActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 58)
     ServerNetworkActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 58)
    }
   }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
  }.buttonStyle(.plain)
 }
}

private struct FleetRowsRow: View {
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let m = FleetMetrics(state: state, hardware: hardware, now: now, range: range)
  let sample = m.sample
  let readings = state.load(in: range, now: now)
  let cpuSeries = readings.map { $0?.percent }
  let memorySeries = readings.map { $0?.memory }
  let traffic = state.traffic(for: sample?.preferredInterface, in: range, now: now)
  let peak = max(65_536, (traffic.compactMap { $0?.received } + traffic.compactMap { $0?.sent }).max() ?? 0)
  // Ряд для спарклайна: пропуски замера остаются пропусками, а не нулями.
  let rxSeries: [Double?] = traffic.map { element in element.flatMap { $0.received }.map { $0 / peak } }
  let txSeries: [Double?] = traffic.map { element in element.flatMap { $0.sent }.map { $0 / peak } }
  Button(action: open) {
   HStack(spacing: 10) {
    Circle().fill(sample != nil ? Color.green : Color.orange).frame(width: 7, height: 7)
    Text(config.name).font(.subheadline.weight(.semibold)).lineLimit(1).frame(width: 150, alignment: .leading)
    Text(addressWithCountry(config.target + ":" + String(config.port), geo))
     .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).frame(width: 170, alignment: .leading)
    FleetColumn(title: "CPU", value: MetricPresentation.percent(m.cpu), fraction: GaugeScale.fraction(m.cpu, maximum: 100))
    FleetColumn(title: "RAM", value: measuredPercent(m.memoryUsed, m.memoryTotal), fraction: GaugeScale.fraction(m.memoryUsed, maximum: m.memoryTotal))
    FleetColumn(title: "SWAP", value: measuredPercent(m.swapUsed, m.swapTotal), fraction: GaugeScale.fraction(m.swapUsed, maximum: m.swapTotal))
    FleetColumn(title: "Диск", value: measuredPercent(m.diskUsed, m.diskTotal), fraction: GaugeScale.fraction(m.diskUsed, maximum: m.diskTotal))
    FleetColumn(title: "Сеть ↓↑", value: fleetRateText(m.rx) + " / " + fleetRateText(m.tx), fraction: nil)
    FleetSpark(values: cpuSeries, secondary: memorySeries, color: InstrumentTheme.lime, secondColor: InstrumentTheme.amber)
     .frame(width: 120, height: 22)
    FleetSpark(values: rxSeries, secondary: txSeries, color: InstrumentTheme.lime, secondColor: InstrumentTheme.cyan)
     .frame(width: 120, height: 22)
    Text(fleetStatusLine(state: state, now: now)).font(.system(size: 9, design: .monospaced))
     .foregroundStyle(.secondary).lineLimit(1).frame(width: 150, alignment: .trailing)
   }.padding(.horizontal, 8).padding(.vertical, 5).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.22), in: RoundedRectangle(cornerRadius: 8))
  }.buttonStyle(.plain)
 }
}

private struct FleetColumn: View {
 let title: String
 let value: String
 let fraction: Double?
 var body: some View {
  VStack(alignment: .leading, spacing: 1) {
   Text(title).font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1)
   Text(value).font(.system(size: 12.5, weight: .semibold, design: .rounded))
    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
   FleetBar(fraction: fraction, color: InstrumentTheme.lime)
  }.frame(width: 78, alignment: .leading)
 }
}

private struct FleetNeedlesRow: View {
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let m = FleetMetrics(state: state, hardware: hardware, now: now, range: range)
  let sample = m.sample
  let trafficMax = max(65_536, (m.peakRX ?? 0))
  Button(action: open) {
   VStack(alignment: .leading, spacing: 5) {
    FleetCardHeader(name: config.name, address: addressWithCountry(config.target + ":" + String(config.port), geo),
                    detail: fleetStatusLine(state: state, now: now), live: sample != nil)
    HStack(spacing: 6) {
     FleetDial(fraction: GaugeScale.fraction(m.cpu, maximum: 100), value: MetricPresentation.percent(m.cpu),
               title: "CPU", detail: fleetCoresText(m.cores), color: InstrumentTheme.lime)
     FleetDial(fraction: GaugeScale.fraction(m.memoryUsed, maximum: m.memoryTotal), value: measuredPercent(m.memoryUsed, m.memoryTotal),
               title: "RAM", detail: fleetPairText(m.memoryUsed, m.memoryTotal), color: InstrumentTheme.lime)
     FleetDial(fraction: GaugeScale.fraction(m.swapUsed, maximum: m.swapTotal), value: measuredPercent(m.swapUsed, m.swapTotal),
               title: "SWAP", detail: fleetPairText(m.swapUsed, m.swapTotal), color: InstrumentTheme.lime)
     FleetDial(fraction: GaugeScale.fraction(m.diskUsed, maximum: m.diskTotal), value: measuredPercent(m.diskUsed, m.diskTotal),
               title: "Диск /", detail: fleetPairText(m.diskUsed, m.diskTotal), color: InstrumentTheme.lime)
     FleetDial(fraction: GaugeScale.fraction(m.rx, maximum: trafficMax), value: fleetRateText(m.rx),
               title: "Приём ↓", detail: "макс " + fleetRateText(m.peakRX), color: InstrumentTheme.lime)
     FleetDial(fraction: GaugeScale.fraction(m.tx, maximum: trafficMax), value: fleetRateText(m.tx),
               title: "Отдача ↑", detail: "макс " + fleetRateText(m.peakTX), color: InstrumentTheme.cyan)
     Spacer(minLength: 8)
     ServerLoadActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 62)
     ServerNetworkActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 62)
    }
   }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
  }.buttonStyle(.plain)
 }
}

private struct FleetChipsRow: View {
 let config: ServerConfig
 let state: ServerState
 let geo: ServerGeo?
 let hardware: ServerTelemetry?
 let now: Double
 let range: ServerHistoryRange
 let open: () -> Void
 var body: some View {
  let m = FleetMetrics(state: state, hardware: hardware, now: now, range: range)
  let sample = m.sample
  Button(action: open) {
   VStack(alignment: .leading, spacing: 5) {
    FleetCardHeader(name: config.name, address: addressWithCountry(config.target + ":" + String(config.port), geo),
                    detail: fleetStatusLine(state: state, now: now), live: sample != nil)
    HStack(spacing: 6) {
     FleetTile(title: "CPU", value: MetricPresentation.percent(m.cpu), detail: fleetCoresText(m.cores),
               fraction: GaugeScale.fraction(m.cpu, maximum: 100), color: InstrumentTheme.lime)
     FleetTile(title: "Память", value: measuredPercent(m.memoryUsed, m.memoryTotal), detail: fleetPairText(m.memoryUsed, m.memoryTotal),
               fraction: GaugeScale.fraction(m.memoryUsed, maximum: m.memoryTotal), color: InstrumentTheme.amber)
     FleetTile(title: "Диск /", value: measuredPercent(m.diskUsed, m.diskTotal), detail: fleetPairText(m.diskUsed, m.diskTotal),
               fraction: GaugeScale.fraction(m.diskUsed, maximum: m.diskTotal), color: InstrumentTheme.lime)
     FleetTile(title: "Сеть ↓↑", value: fleetRateText(m.rx) + " / " + fleetRateText(m.tx),
               detail: "макс " + fleetRateText(m.peakRX) + " / " + fleetRateText(m.peakTX),
               fraction: nil, color: InstrumentTheme.cyan)
     Spacer(minLength: 8)
     ServerLoadActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 60)
     ServerNetworkActivity(state: state, sample: sample, now: now, range: range, compact: true)
      .frame(maxWidth: .infinity).frame(height: 60)
    }
   }.padding(7).frame(maxWidth: .infinity, alignment: .leading)
    .background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 10))
  }.buttonStyle(.plain)
 }
}

/// Monotone cubic through the real samples: no kinks and, unlike Catmull-Rom,
/// no overshoot — the curve never leaves the range of its neighbouring points,
/// so a single spike cannot bend back into a loop.
/// `clampHeight` keeps every control point inside the plot.
private func smoothPath(_ points: [CGPoint], clampHeight: CGFloat? = nil) -> Path {
 var path = Path()
 guard let first = points.first else { return path }
 let clamp: (CGFloat) -> CGFloat = { value in
  guard let clampHeight else { return value }
  return min(max(value, 0), clampHeight)
 }
 path.move(to: CGPoint(x: first.x, y: clamp(first.y)))
 guard points.count > 1 else { return path }
 guard points.count > 2 else {
  path.addLine(to: CGPoint(x: points[1].x, y: clamp(points[1].y)))
  return path
 }
 let count = points.count
 var slope = [CGFloat](repeating: 0, count: count - 1)
 for index in 0..<(count - 1) {
  let dx = points[index + 1].x - points[index].x
  slope[index] = dx == 0 ? 0 : (points[index + 1].y - points[index].y) / dx
 }
 var tangent = [CGFloat](repeating: 0, count: count)
 tangent[0] = slope[0]
 tangent[count - 1] = slope[count - 2]
 for index in 1..<(count - 1) {
  tangent[index] = slope[index - 1] * slope[index] <= 0 ? 0 : (slope[index - 1] + slope[index]) / 2
 }
 // Fritsch–Carlson: ограничиваем наклоны, иначе на пике кривая загибается.
 for index in 0..<(count - 1) where slope[index] != 0 {
  let a = tangent[index] / slope[index], b = tangent[index + 1] / slope[index]
  let norm = a * a + b * b
  if norm > 9 {
   let scale = 3 / norm.squareRoot()
   tangent[index] = scale * a * slope[index]
   tangent[index + 1] = scale * b * slope[index]
  }
 }
 for index in 0..<(count - 1) {
  let dx = points[index + 1].x - points[index].x
  guard dx != 0 else { path.addLine(to: CGPoint(x: points[index + 1].x, y: clamp(points[index + 1].y))); continue }
  path.addCurve(to: CGPoint(x: points[index + 1].x, y: clamp(points[index + 1].y)),
                control1: CGPoint(x: points[index].x + dx / 3,
                                  y: clamp(points[index].y + tangent[index] * dx / 3)),
                control2: CGPoint(x: points[index + 1].x - dx / 3,
                                  y: clamp(points[index + 1].y - tangent[index + 1] * dx / 3)))
 }
 return path
}

/// Подпись серии в заголовке графика: точка цвета и текущее значение.
private func chartLegend(color: Color, text: String) -> some View {
 HStack(spacing: 3) {
  Circle().fill(color).frame(width: 6, height: 6)
  Text(text)
   .font(.system(size: 9, weight: .medium, design: .monospaced))
   .foregroundStyle(.secondary).lineLimit(1)
 }
}

/// Непрерывные куски серии. Пропуск замера или пауза между опросами дают разрыв:
/// рисовать его провалом к половине пика нельзя — это читается как «величина упала»,
/// хотя сервер просто не ответил. Разрыв соединяется пунктиром.
private func chartSeriesSegments<T>(_ readings: [T?], size: CGSize, now: Double, range: ServerHistoryRange,
                                    timestamp: (T) -> Double, value: (T) -> Double?) -> [[CGPoint]] {
 guard size.width > 0, size.height > 0, range.seconds > 0, now.isFinite else { return [] }
 var segments: [[CGPoint]] = []
 var current: [CGPoint] = []
 var previousAt: Double?
 var broken = false
 func flush() {
  if !current.isEmpty { segments.append(current); current = [] }
 }
 for item in readings {
  guard let item, let measured = value(item), measured.isFinite else { broken = true; continue }
  let at = timestamp(item)
  guard at.isFinite else { broken = true; continue }
  let x = size.width * CGFloat((at - (now - range.seconds)) / range.seconds)
  let y = size.height * CGFloat(1 - min(1, max(0, measured / 100)))
  if broken {
   flush(); broken = false
  } else if let previousAt, at - previousAt > 45 {
   flush()
  }
  current.append(CGPoint(x: x, y: y))
  previousAt = at
 }
 flush()
 return segments
}

/// Линия серии: куски сплошные и с точками замеров, разрывы — пунктиром.
/// Края окна держат крайние замеры, чтобы линия не «догоняла» данные.
private func drawChartSeries(_ context: GraphicsContext, segments: [[CGPoint]], size: CGSize,
                             color: Color, dot: CGFloat) {
 for (index, segment) in segments.enumerated() {
  guard let first = segment.first, let last = segment.last else { continue }
  if index > 0, let previousLast = segments[index - 1].last {
   var bridge = Path()
   bridge.move(to: previousLast)
   bridge.addLine(to: first)
   context.stroke(bridge, with: .color(color.opacity(0.55)),
                  style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
  }
  var drawable = segment
  if index == 0, first.x > 1 {
   drawable.insert(CGPoint(x: 0, y: first.y), at: 0)
  }
  if index == segments.count - 1, last.x < size.width - 1 {
   drawable.append(CGPoint(x: size.width, y: last.y))
  }
  if drawable.count > 1 {
   context.stroke(smoothPath(drawable, clampHeight: size.height), with: .color(color), lineWidth: 1.5)
  }
  if dot > 0 {
   for point in segment {
    context.fill(Path(ellipseIn: CGRect(x: point.x - dot, y: point.y - dot, width: dot * 2, height: dot * 2)),
                 with: .color(color))
   }
  }
 }
}

/// Левая шкала графика: верх, середина, ноль.
private func chartAxisLabels(top: String, middle: String, bottom: String, compact: Bool) -> some View {
 VStack(alignment: .trailing, spacing: 0) {
  Text(top); Spacer(minLength: 0); Text(middle); Spacer(minLength: 0); Text(bottom)
 }.font(.system(size: compact ? 7 : 8, weight: .medium, design: .monospaced))
  .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
  .frame(width: compact ? 26 : 34)
}

/// Подпись скорости для оси: «2,0 М/с», а не «2,0 MiB».
private func axisRate(_ value: Double) -> String {
 let presentation = NetworkPresentation(value)
 // Ниже 1 КиБ/с показываем ноль: иначе ось пишет «1 К/с» на пустом графике.
 guard value >= 1024, presentation.available else { return "0" }
 return presentation.displayNumber + (presentation.unit == "MiB" ? " М/с" : " К/с")
}

/// Number only, for the compact chart title: "7.5", not "7.5 К/с".
private func compactRate(_ value: Double?) -> String {
 let presentation = NetworkPresentation(value)
 guard presentation.available else { return "—" }
 // Без буквы «14.0↓» не говорит ничего: мегабайты это или килобайты.
 return presentation.displayNumber + (presentation.unit == "MiB" ? "М" : "К")
}

/// Light quarter grid behind both trend charts: 25/50/75 % of the plot plus a
/// baseline, so a flat line is readable without an axis.
private func drawChartGrid(_ context: GraphicsContext, size: CGSize) {
 for step in 1...3 {
  let y = size.height * Double(step) / 4
  var grid = Path()
  grid.move(to: CGPoint(x: 0, y: y))
  grid.addLine(to: CGPoint(x: size.width, y: y))
  context.stroke(grid, with: .color(.primary.opacity(0.12)),
                 style: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
 }
 var baseline = Path()
 baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
 baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
 context.stroke(baseline, with: .color(.primary.opacity(0.20)), style: StrokeStyle(lineWidth: 0.5))
}

private struct ServerLoadActivity: View {
 let state: ServerState
 let sample: ServerTelemetry?
 let now: Double
 var range: ServerHistoryRange = .fiveMinutes
 /// Compact mode is used by the fleet card: shorter title with both live values.
 var compact = false
 @State private var hoverX: CGFloat?
 var body: some View {
  let readings = state.load(in: range, now: now)
  let cpu = MetricPresentation.percent(sample?.cpuPercent)
  let memory = MetricPresentation.percent(sample?.memoryPercent)
  let hasGPU = readings.contains { $0?.gpu != nil }
  let title: String = compact ? "CPU " + cpu + " · Память " + memory : (hasGPU ? "История" : "История · CPU и память")
  let hasReadings = readings.contains { point in
   guard let point else { return false }
   return point.percent != nil || point.memory != nil || point.gpu != nil
  }
  VStack(alignment: .leading, spacing: 4) {
   HStack(spacing: 6) {
    Text(title)
     .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    Spacer(minLength: 0)
    if !compact {
     chartLegend(color: InstrumentTheme.lime, text: "CPU " + cpu)
     chartLegend(color: InstrumentTheme.amber, text: "Память " + memory)
     if hasGPU { chartLegend(color: .purple, text: "GPU " + MetricPresentation.percent(sample?.gpuPercent)) }
    }
   }
   if hasReadings {
    HStack(alignment: .top, spacing: 3) {
     chartAxisLabels(top: "100%", middle: "50%", bottom: "0%", compact: compact)
     Canvas { context, size in
     drawChartGrid(context, size: size)
     // Память рисуется первой: линия CPU остаётся сверху и не тонет под ней.
     let memorySegments = chartSeriesSegments(readings, size: size, now: now, range: range,
                                              timestamp: { $0.sampledAt }, value: { $0.memory })
     let cpuSegments = chartSeriesSegments(readings, size: size, now: now, range: range,
                                           timestamp: { $0.sampledAt }, value: { $0.percent })
     drawChartSeries(context, segments: memorySegments, size: size, color: InstrumentTheme.amber, dot: 1.2)
     drawChartSeries(context, segments: cpuSegments, size: size, color: InstrumentTheme.lime, dot: 1.5)
     if hasGPU && !compact {
      let gpuSegments = chartSeriesSegments(readings, size: size, now: now, range: range,
                                            timestamp: { $0.sampledAt }, value: { $0.gpu })
      drawChartSeries(context, segments: gpuSegments, size: size, color: .purple, dot: 1.4)
     }
     if let hoverX, size.width > 0 {
      let moment = now - range.seconds + Double(hoverX / size.width) * range.seconds
      let measured = readings.compactMap { $0 }.filter { $0.percent != nil || $0.memory != nil || $0.gpu != nil }
      if let nearest = measured.min(by: { abs($0.sampledAt - moment) < abs($1.sampledAt - moment) }) {
       let x = size.width * CGFloat((nearest.sampledAt - (now - range.seconds)) / range.seconds)
       drawChartCursor(context, size: size, x: x, accent: InstrumentTheme.lime)
       if let percent = nearest.percent {
        drawChartDot(context, x: x, y: size.height * CGFloat(1 - min(1, max(0, percent / 100))),
                     accent: InstrumentTheme.lime)
       }
       if let memory = nearest.memory {
        drawChartDot(context, x: x, y: size.height * CGFloat(1 - min(1, max(0, memory / 100))),
                     accent: InstrumentTheme.amber)
       }
       var labels = [chartTimeLabel(nearest.sampledAt),
                     "CPU " + MetricPresentation.percent(nearest.percent),
                     "Память " + MetricPresentation.percent(nearest.memory)]
       if hasGPU && !compact {
        labels.append("GPU " + MetricPresentation.percent(nearest.gpu))
        if let load = nearest.gpu {
         drawChartDot(context, x: x, y: size.height * CGFloat(1 - load / 100), accent: .purple)
        }
       }
       drawChartTip(context, size: size, at: x, lines: labels, accent: InstrumentTheme.lime)
      }
     }
     }.chartHoverTracking($hoverX)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityLabel("История измеренной загрузки CPU и занятой памяти: шкала 0–100 %")
    }
   } else {
    Text("История CPU и памяти: Н/Д").font(.caption2).foregroundStyle(.secondary)
     .frame(maxWidth: .infinity, maxHeight: .infinity)
   }
   ServerHistoryAxis(range: range, now: now)
  }.frame(maxWidth: .infinity)
 }
}

private struct ServerHistoryAxis: View {
 let range: ServerHistoryRange
 let now: Double
 private func clock(_ time: Double) -> String {
  guard time.isFinite, time >= 0, time < 4_102_444_800 else { return "—" }
  let components = Calendar.current.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: time))
  return String(format: "%02d:%02d", components.hour ?? 0, components.minute ?? 0)
 }
 var body: some View {
  HStack(spacing: 1) {
   Text(clock(now - range.seconds))
   Spacer(minLength: 1)
   Text(clock(now - range.seconds / 2))
   Spacer(minLength: 1)
   Text(clock(now))
  }.font(.system(size: 8, weight: .medium, design: .monospaced))
   .foregroundStyle(.secondary).lineLimit(1)
   .accessibilityLabel("Время от " + clock(now - range.seconds) + " до " + clock(now))
 }
}

private struct ServerNetworkActivity: View {
 let state: ServerState
 let sample: ServerTelemetry?
 let now: Double
 var range: ServerHistoryRange = .fiveMinutes
 var interface: String? = nil
 /// Compact mode (fleet card): short title that carries both live rates, and no
 /// separate rate widgets, which keeps the chart's minimum width small.
 var compact = false
 @State private var hoverX: CGFloat?
 var body: some View {
  let name = interface ?? sample?.preferredInterface ?? state.knownInterface
  let rx = sample?.network.first(where: { $0.name == name })?.rx
  let tx = sample?.network.first(where: { $0.name == name })?.tx
  let readings = state.traffic(for: name, in: range, now: now)
  let rxMax = readings.compactMap { $0?.received }.max() ?? 0
  let txMax = readings.compactMap { $0?.sent }.max() ?? 0
  let scale = max(1, max(rxMax, txMax))
  let down = compactRate(rx) + "↓"
  let up = compactRate(tx) + "↑"
  let rates = down + " " + up
  let title: String = compact ? "Сеть · " + rates : "Сеть · " + (name ?? "Н/Д")
  VStack(alignment: .leading, spacing: 4) {
   HStack(spacing: 6) {
    Text(title)
     .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
    Spacer(minLength: 0)
    if !compact {
     NetworkRateValue(value: rx, direction: "↓", size: 11)
      .foregroundStyle(InstrumentTheme.lime)
     NetworkRateValue(value: tx, direction: "↑", size: 11)
      .foregroundStyle(InstrumentTheme.cyan)
    }
   }
   if readings.contains(where: { $0?.hasMeasurement == true }) {
    HStack(alignment: .top, spacing: 3) {
     chartAxisLabels(top: axisRate(scale), middle: axisRate(scale / 2), bottom: "0", compact: compact)
     Canvas { context, size in
     drawChartGrid(context, size: size)
     for incoming in [true, false] {
      let color = incoming ? InstrumentTheme.lime : InstrumentTheme.cyan
      // То же для приёма и отдачи: пропуск садится на половину своего пика.
      var pts: [CGPoint] = []
      var previous: ServerTrafficPoint?
      var dropToZero = false
      let seriesPeak = readings.compactMap { incoming ? $0?.received : $0?.sent }.max() ?? 0
      let fillY = max(0, Double(size.height) * (1 - min(1, (seriesPeak / 2) / scale)))
      func zero(_ x: Double) { pts.append(CGPoint(x: x, y: fillY)) }
      var firstSampleX: Double?
      var firstSampleY: Double = 0
      var lastSampleX: Double = 0
      var lastSampleY: Double = 0
      for point in readings {
       guard let point, let value = incoming ? point.received : point.sent else { dropToZero = true; continue }
       let x = Double(size.width) * ((point.sampledAt - (now - range.seconds)) / range.seconds)
       let y = Double(size.height) * (1 - min(1, value / scale))
       let position = CGPoint(x: x, y: y)
       if firstSampleX == nil { firstSampleX = x; firstSampleY = y }
       lastSampleX = x; lastSampleY = y
       if dropToZero {
        zero(Double(pts.last?.x ?? 0)); zero(x); dropToZero = false
       } else if let previous, !point.follows(previous) {
        zero(Double(pts.last?.x ?? CGFloat(x))); zero(x)
       }
       pts.append(position)
       previous = point
       context.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)),
        with: .color(color))
      }
      if dropToZero { zero(Double(size.width)) }
      // Та же непрерывность для приёма и отдачи: края держат крайние значения.
      if let firstX = firstSampleX, firstX > 1 {
       pts.insert(CGPoint(x: 0, y: firstSampleY), at: 0)
      }
      if !dropToZero, lastSampleX < Double(size.width) - 1 {
       pts.append(CGPoint(x: Double(size.width), y: lastSampleY))
      }
      if pts.count > 1 {
       context.stroke(smoothPath(pts, clampHeight: size.height), with: .color(color), lineWidth: 1.5)
      }
     }
     // Курсор: время замера и обе скорости в этой точке.
     if let hoverX, size.width > 0 {
      let moment = now - range.seconds + Double(hoverX / size.width) * range.seconds
      let measured = readings.compactMap { $0 }.filter { $0.hasMeasurement }
      if let nearest = measured.min(by: { abs($0.sampledAt - moment) < abs($1.sampledAt - moment) }) {
       let x = size.width * CGFloat((nearest.sampledAt - (now - range.seconds)) / range.seconds)
       drawChartCursor(context, size: size, x: x, accent: InstrumentTheme.cyan)
       if let received = nearest.received {
        drawChartDot(context, x: x, y: size.height * CGFloat(1 - min(1, received / scale)), accent: InstrumentTheme.lime)
       }
       if let sent = nearest.sent {
        drawChartDot(context, x: x, y: size.height * CGFloat(1 - min(1, sent / scale)), accent: InstrumentTheme.cyan)
       }
       drawChartTip(context, size: size, at: x,
                    lines: [chartTimeLabel(nearest.sampledAt),
                            chartRateText(nearest.received) + " ↓   " + chartRateText(nearest.sent) + " ↑"],
                    accent: InstrumentTheme.cyan)
      }
     }
     }.chartHoverTracking($hoverX)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityLabel("История реально измеренной активности сети: шкала по максимуму периода " + axisRate(scale))
    }
   } else {
    Text("Нет свежих данных сети").font(.caption2).foregroundStyle(.secondary)
     .frame(maxWidth: .infinity, maxHeight: .infinity)
   }
   ServerHistoryAxis(range: range, now: now)
  }.frame(maxWidth: .infinity)
 }
}

private struct ServerAddSheet: View {
 @ObservedObject var model: ServersModel
 var body: some View {
  VStack(alignment: .leading, spacing: 14) {
   Text(model.editing == nil ? "Добавить сервер" : "Настройки сервера").font(.title2.bold())
   Form {
    TextField("Название", text: $model.draftName)
    TextField("IP-адрес или домен SSH", text: Binding(get: { model.draftHost }, set: { model.draftHost = $0 }))
    TextField("Логин SSH", text: Binding(get: { model.draftUser }, set: { model.draftUser = $0 }))
    TextField("SSH-порт (1–65535)", text: $model.draftPort)
    Picker("Аутентификация", selection: $model.draftAuthentication) {
     Text("SSH-ключ / ssh-agent").tag(ServerConfig.Authentication.key)
     Text("Логин и пароль").tag(ServerConfig.Authentication.password)
    }.pickerStyle(.segmented)
    Picker("Профиль проб", selection: $model.draftRole) {
     Text("bot — CoinLogy").tag("bot")
     Text("agent — EMCx / Hermes").tag("agent")
     Text("mac-ai — macOS / Ollama").tag("mac-ai")
    }
    if model.draftAuthentication == .key {
     TextField("SSH identityFile (необязательно, /полный/путь)", text: $model.draftIdentity)
    } else {
     SecureField(model.editing?.passwordReference == nil ? "Пароль SSH" : "Новый пароль (пусто — оставить прежний)", text: $model.draftPassword)
     Text("Пароль хранится только в Связке ключей этого Mac, не в JSON. При смене логина, хоста или порта введите пароль заново.").font(.caption).foregroundStyle(.secondary)
    }
    TextField("Домен для заголовка (необязательно)", text: $model.draftDomain)
    TextField("IP для заголовка (необязательно)", text: $model.draftIP)
    TextField("Страна вручную, ISO (необязательно, например DE)", text: $model.draftCountry)
     .help("Две латинские буквы ISO 3166-1: страна с флагом показывается вместо ответа геосервиса.")
   }
   Text("Linux + python3: CPU, RAM, SWAP, диск / и интерфейсы. bot: vpn-bot, coinlogy-admin, coinlogy-monitor. agent: docker и контейнер emcx-hermes. mac-ai: macOS, CPU, RAM (оценка доступной памяти), диск, сеть, Ollama и локальный чат. Температура — Н/Д при отсутствии датчика. Произвольные команды не поддерживаются.").font(.caption).foregroundStyle(.secondary)
   Text("Нужен доверенный ключ хоста в known_hosts (для нестандартного порта — [хост]:порт). Проверка обязательна: новые ключи автоматически не принимаются. В режиме пароля SSH config, прокси, keyboard-interactive и 2FA не используются. Домен/IP — подписи; для mac-ai указанный домен также проверяется через HTTPS /ai/.").font(.caption).foregroundStyle(.secondary)
   Text("После подтверждения: сохранение в ~/Library/Application Support/macdir/servers.json и начало опроса только для чтения. Ключи не копируются; службы на сервере не изменяются. При замене пароля/переходе на ключ удаляется только прежний пароль этой записи diakitw.").font(.caption)
   if let error = model.managementError { Text(error).foregroundStyle(.orange).font(.caption) }
   HStack {
    Spacer()
    Button("Отмена", role: .cancel) { model.draftPassword = ""; model.adding = false; model.managementError = nil }.keyboardShortcut(.cancelAction)
    Button(model.editing == nil ? "Добавить и начать мониторинг" : "Сохранить настройки") { model.addServer() }
     .disabled(model.draftName.isEmpty || model.draftHost.isEmpty || model.draftUser.isEmpty || (try? ServerConfig.parsePort(model.draftPort)) == nil)
   }
  }.padding(24).frame(width: 640)
   .onDisappear { model.draftPassword = "" }
   .onChange(of: model.draftAuthentication) { _, _ in model.draftPassword = "" }
 }
}

private struct ServerHostPanel: View {
 let config: ServerConfig
 let state: ServerState
 var geo: ServerGeo? = nil
 let hardware: ServerTelemetry?
 let hardwareLabel: String
 let now: Double
 let busy: Bool
 let interval: Int
 var range: ServerHistoryRange = .fiveMinutes
 @Binding var selection: String
 private var sample: ServerTelemetry? { state.current(now: now) }
 private var network: ServerNetwork? { sample?.network.first { $0.name == selection } }
 var body: some View {
  VStack(alignment: .leading, spacing: 10) {
   HStack {
    VStack(alignment: .leading, spacing: 4) {
     Text(config.name).font(.title2.bold())
     Text(addressWithCountry(config.headerAddress, geo))
      .font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
     Text(ServerTelemetry.hardwareSummary(hardware)).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
      .help("vCPU — логические процессоры ОС, не физические ядра. RAM — MemTotal; диск — полный размер файловой системы /. GiB = 2³⁰ байт.")
     Text(hardwareLabel).font(.caption2).foregroundStyle(.secondary).help(hardwareLabel + ". Кэш характеристик: 24 ч; при ошибке повтор через 30 мин. Живые показатели и их знаменатели RAM/диска обновляются каждые \(interval) с.")
    }
    Text(config.role == "mac-ai" ? "macOS / ИИ" : (config.role == "bot" ? "VPN / bot" : "EMCx / Hermes")).font(.caption).foregroundStyle(.secondary)
    Spacer()
    if busy { ProgressView().controlSize(.small) }
    Text(sample != nil ? "Доступен" : (state.error?.rawValue ?? "Нет свежих данных"))
     .foregroundStyle(sample != nil ? Color.green : Color.secondary)
   }
   HStack(spacing: 10) {
    GaugeTile(symbol: "cpu", title: "CPU", value: MetricPresentation.percent(sample?.cpuPercent), detail: "Логические ядра: " + (hardware?.cpuCount.map { String(format: "%.0f", $0) } ?? "Н/Д"), fraction: GaugeScale.fraction(sample?.cpuPercent, maximum: 100), tickLabels: [])
    GaugeTile(symbol: "memorychip", title: "RAM", value: measuredPercent(sample?.memoryUsed, sample?.memoryTotal), detail: measuredPair(sample?.memoryUsed, sample?.memoryTotal), fraction: GaugeScale.fraction(sample?.memoryUsed, maximum: sample?.memoryTotal), tickLabels: [], explanation: config.role == "mac-ai" ? "Оценка: общий объём минус free + inactive + speculative; GiB = 2³⁰ байт" : "MemTotal − MemAvailable; GiB = 2³⁰ байт")
    if let cards = sample?.gpus, !cards.isEmpty {
     GPUCard(cards: cards)
    }
    GaugeTile(symbol: "arrow.left.arrow.right", title: "SWAP", value: measuredPercent(sample?.swapUsed, sample?.swapTotal), detail: measuredPair(sample?.swapUsed, sample?.swapTotal), fraction: GaugeScale.fraction(sample?.swapUsed, maximum: sample?.swapTotal), tickLabels: [], explanation: MetricPresentation.swapExplanation)
    GaugeTile(symbol: "internaldrive", title: "ДИСК /", value: measuredPercent(sample?.diskUsed, sample?.diskTotal), detail: measuredPair(sample?.diskUsed, sample?.diskTotal) + "\nКорневая файловая система", fraction: GaugeScale.fraction(sample?.diskUsed, maximum: sample?.diskTotal), tickLabels: [])
   }
   HStack {
    Picker("Интерфейс", selection: $selection) {
     ForEach(Array(Set((state.lastSuccess?.network.map(\.name) ?? []) + [selection])).sorted(), id: \.self) { Text($0.isEmpty ? "Н/Д" : $0).tag($0) }
    }.frame(width: 210)
    NetworkRateValue(value: network?.rx, direction: "↓")
     .foregroundStyle(network?.rx == nil ? Color.secondary : Color(red: 0.65, green: 0.90, blue: 0.25))
    NetworkRateValue(value: network?.tx, direction: "↑")
     .foregroundStyle(network?.tx == nil ? Color.secondary : Color(red: 0.30, green: 0.75, blue: 1.0))
    Spacer()
    Text("Uptime " + MetricPresentation.number(sample?.uptimeSeconds.map { $0 / 3600 }) + " ч").font(.caption)
   }.font(.system(size: 24, weight: .semibold, design: .monospaced))
   HStack {
    Text("Снимок: " + serverTime(sample?.sampledAt))
    Spacer()
    Text("Последний успешный: " + serverTime(state.lastSuccess?.sampledAt))
   }.font(.caption).foregroundStyle(.secondary)
   if config.role == "mac-ai" {
    HStack {
     Text("Температура: " + MetricPresentation.number(sample?.temperatureCelsius) + " °C")
     Spacer()
     Text("Моделей Ollama: " + (sample?.modelCount.map { String(format: "%.0f", $0) } ?? "Н/Д"))
    }.font(.caption).foregroundStyle(.secondary)
    Text("chat-http / chat-https: доступность HTTP(S), включая вход; не проверяет генерацию ответов.").font(.caption2).foregroundStyle(.secondary)
   }
   if let sample, !sample.services.isEmpty {
    HStack { ForEach(Array(sample.services.enumerated()), id: \.offset) { _, service in
     Label(service.name + ": " + service.state, systemImage: ["active", "running"].contains(service.state) ? "checkmark.circle" : "questionmark.circle")
      .foregroundStyle(["active", "running"].contains(service.state) ? Color.green : Color.secondary)
    } }.font(.caption)
   } else { Text("Службы: Н/Д").font(.caption).foregroundStyle(.secondary) }
   HStack(spacing: 10) {
    ServerLoadActivity(state: state, sample: sample, now: now, range: range)
    ServerNetworkActivity(state: state, sample: sample, now: now, range: range, interface: selection)
   }.frame(height: 150)

  }.padding(16).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 16))
 }
}

// CLI uses exactly the same sampler, but never creates NSApplication or the Mac model.
func printServerSnapshot() {
 do {
  let configs = try ServerConfig.load(); let probe = try ServerSampler.bundledProbe()
  for config in configs {
   switch ServerSampler.sample(config, probe: probe) {
   case .success(let sample):
    let data = try JSONEncoder().encode(sample)
    print(config.name + "\t" + String(decoding: data, as: UTF8.self))
   case .failure(let error): print(config.name + "\t" + error.rawValue)
   }
  }
 } catch let error as ServerError { print(error.rawValue) }
 catch { print(ServerError.config.rawValue) }
}
