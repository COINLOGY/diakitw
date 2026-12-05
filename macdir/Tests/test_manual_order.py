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
assert 'ForEach(model.configs) { config in connectionRow(config) }' in tree
assert 'sorted(by: { $0.name' not in panel, 'пересортировка по имени скрыла бы ручной порядок'
print('ручной порядок списка: связка на месте')
