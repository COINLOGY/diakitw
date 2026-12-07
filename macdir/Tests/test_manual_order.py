"""Ручной порядок списка: связка хранилища, модели и строки списка.

Проверяется исходник, а не отрисовка: гейт ловит разрыв между ними (например,
кнопки есть, а сохранения порядка нет) и возврат к сортировке по имени.
"""
from pathlib import Path

p = Path(__file__).resolve().parents[1]
store = (p / 'Sources/MacdirCore/ServerConfigStore.swift').read_text()
assert 'public func move(id: String, offset: Int, expected: Snapshot) throws -> Snapshot' in store
assert 'objects.swapAt(index, target)' in store, 'порядок меняется обменом с соседней записью'
assert 'guard offset == -1 || offset == 1' in store, 'шаг только на одну позицию'
assert 'guard objects.indices.contains(target)' in store, 'край списка не проверяется'
assert store.index('public func move(') < store.index('public func remove(id: String'), 'удаление идёт после ручного порядка'

panel = (p / 'Sources/macdir/ServerPanel.swift').read_text()
assert 'func moveServer(_ config: ServerConfig, up: Bool)' in panel
assert 'store.move(id: config.id, offset: up ? -1 : 1, expected: snapshot)' in panel
assert 'func canMove(_ config: ServerConfig, up: Bool) -> Bool' in panel
assert 'Button("Переместить выше")' in panel and 'Button("Переместить ниже")' in panel
assert 'Button("Переместить выше") { model.moveServer(config, up: true) }' in panel
assert '.disabled(!model.canMove(config, up: true))' in panel
assert '.disabled(!model.canMove(config, up: false))' in panel

# Порядок списка совпадает с порядком файла: пересортировки нет ни в панели, ни в выгрузке.
tree = panel[panel.index('private struct ServerTreePanel: View'):panel.index('struct ServerPanel: View')]
assert 'ForEach(Array(model.configs.enumerated()), id: \\.element.id) { index, config in' in tree
assert 'sorted(by: { $0.name' not in panel, 'пересортировка по имени скрыла бы ручной порядок'
print('ручной порядок списка: связка на месте')
# Перетаскивание строки: жест, приём, одно сохранение при отпускании.
assert '.onDrag {' in panel and 'NSItemProvider(object: config.id as NSString)' in panel
assert '.onDrop(of: [.text], delegate: ServerRowDrop(index: index, dragged: $dragged)' in panel
assert 'model.reorderServer(id, to: target)' in panel
assert 'func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }' in panel
assert 'func performDrop(info: DropInfo) -> Bool {' in panel
assert 'guard let id = dragged else { return false }' in panel, 'приём без перетаскиваемой строки бесполезен'
assert 'public func reorder(id: String, to index: Int, expected: Snapshot) throws -> Snapshot' in store
assert 'objects.remove(at: from)' in store and 'objects.insert(item, at: target)' in store
assert 'let target = min(max(index, 0), objects.count - 1)' in store, 'позиция зажимается в границы'

# Убористая карточка: высота блока приборов, размер шкалы и поля.
assert 'let side = min(66, max(58, (geometry.size.width - 40) / 15))' in panel, 'шкала приборов крупнее нужного'
assert '.frame(height: 84)' in panel and '.frame(height: 111)' not in panel
assert '.padding(7).frame(maxWidth: .infinity, alignment: .leading)' in panel
assert 'VStack(alignment: .leading, spacing: 5) {' in panel
print('убористость и перетаскивание: связка на месте')


# ---- Виды карточки: шесть вариантов, выбор в меню, сохранение выбора ----
assert 'enum ServerCardStyle: String, CaseIterable, Identifiable {' in panel
assert 'case gauges, tiles, rings, rows, needles, chips' in panel, 'шесть видов объявлены одним перечислением'
for title in ['"Приборы"', '"Плитки"', '"Кольца"', '"Строка"', '"Стрелки"', '"Чипы"']:
    assert title in panel, title
assert panel.count('case .gauges: return "') >= 1 and 'case .chips: return "Чипы"' in panel
assert 'UserDefaults.standard.string(forKey: "server.cardStyle")' in panel
assert 'UserDefaults.standard.set(style.rawValue, forKey: "server.cardStyle")' in panel
assert '@Published var cardStyle = ServersModel.storedCardStyle()' in panel
assert 'ForEach(ServerCardStyle.allCases) { style in' in panel
assert 'model.setCardStyle(style)' in panel
assert '.help("Вид карточки сервера: приборы, плитки, кольца, строка, стрелки, чипы. Выбор сохраняется' in panel
# Переключатель покрывает все шесть видов и не теряет данные строки
sw = panel[panel.index('private struct ServerFleetCard: View'):panel.index('private struct FleetTilesRow: View')]
for renderer in ['ServerFleetRow(', 'FleetTilesRow(', 'FleetRingsRow(', 'FleetRowsRow(', 'FleetNeedlesRow(', 'FleetChipsRow(']:
    assert renderer in sw, renderer
assert 'ServerFleetCard(style: model.cardStyle, busy: model.inFlight.contains(config.id), config: config' in panel, 'список рисует выбранный вид'
print('шесть видов карточки: связка на месте')

# ---- Опрос: сервер не должен застревать в «в полёте» ----
assert panel.count('inFlight.remove(config.id)') == 2, 'снятие флага и в guard, и после замера'
assert panel.count('hardwareInFlight.remove(config.id)') == 2, 'выход по удалённой записи и обычный'
assert panel.count('guard generations[config.id] == generation else {') == 2, 'оба запроса проверяют поколение'
for block in panel.split('guard generations[config.id] == generation else {')[1:]:
    head = block.split('return', 1)[0]
    assert 'removeAll' in head and ('inFlight.remove' in head or 'hardwareInFlight.remove' in head), \
        'выход по изменившейся записи обязан снимать флаг опроса'
print('опрос: флаги снимаются на всех выходах')
