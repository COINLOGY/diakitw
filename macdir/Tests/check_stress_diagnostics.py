#!/usr/bin/env python3
"""Гейт краш-теста в диагностике оборудования.

Проверяет, что тяжёлая нагрузка добавлена как отдельный режим с расширенными,
но всё равно жёсткими пределами, с обязательным подтверждением и с остановкой
по нагреву, тайм-ауту и завершению родителя.
"""
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
core = (ROOT / 'Sources/MacdirCore/Diagnostics.swift').read_text()
worker = (ROOT / 'Sources/DiagnosticWorker/main.swift').read_text()
ui = (ROOT / 'Sources/macdir/DiagnosticsWindow.swift').read_text()
summary = (ROOT / 'Sources/MacdirCore/DiagnosticSummary.swift').read_text()

# 1. Обычные тесты остаются в прежних узких рамках, краш-тест — в своих.
assert 'stress ? 600 : 30' in core, 'длительность: 600 с только у краш-теста'
assert 'stress ? 100 : 25' in core, 'скважность до 100 % только у краш-теста'
assert 'stress ? 4096 : 64' in core, 'память до 4 ГиБ только у краш-теста'
assert 'stress ? 4096 * 1048576 : 64 * 1048576' in core, 'потолок памяти по режиму'

# 2. Память краш-теста ограничена долей свободной, и это записано явно.
assert 'let share: UInt64 = stress ? 4 : 8' in core, 'краш-тест берёт не больше 1/4 свободного'

# 3. Пресет и этап не теряются при фильтрации режимов.
assert 'if id == "stress"' in core and 'DiagnosticLimits(seconds: 120, duty: 100' in core
assert '["cpu", "ram", "gpu", "stress"].filter' in core, 'этап stress участвует в плане'

# 4. Рабочий процесс: отдельная ветка на шесть аргументов, валидация пределов.
assert 'a.count == 7 && a[1] == "stress"' in worker, 'у краш-теста свой набор аргументов'
for limit in ['(10...600)', '(10...100)', '(64...4096)', '(1...64)']:
    assert limit in worker, limit
assert 'getppid() == parent' in worker, 'краш-тест проверяет родителя на старте'

# 5. Нагрузка реально параллельная и с проверкой результата.
assert 'for index in 0..<threads' in worker, 'ядра нагружаются параллельно'
assert 'DispatchQueue.global(qos: .userInitiated).async' in worker, 'потоки не на главной очереди'
assert 'DiagnosticWork.cpuMatches' in worker, 'результат каждого пакета сверяется'
assert 'DiagnosticWork.verify(chunk' in worker, 'память сверяется после записи'
assert 'free(memory)' in worker, 'память освобождается'

# 6. Остановка: нагрев, тайм-аут, смерть родителя — в сторожевом потоке.
assert 'thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical' in worker
assert '_exit(74)' in worker and '_exit(75)' in worker and '_exit(76)' in worker
assert 'unavailable-memory' in worker and 'code: 69' in worker

# 7. Интерфейс: отдельный пресет, предупреждение и галочка подтверждения.
assert 'Text("Краш-тест · все ядра + память").tag("stress")' in ui
assert 'Тяжёлая нагрузка: машина нагреется и может подтормаживать' in ui
assert 'model.stressAcknowledged' in ui
assert 'model.preset == "stress" && !model.stressAcknowledged' in ui, 'без галочки запуск закрыт'
assert 'Запустить краш-тест?' in ui, 'отдельное подтверждение'
assert 'Нагрев системы: ' in ui, 'живое состояние нагрева видно'
assert 'String(limits.threads), parent]' in ui, 'число потоков доходит до воркера'

# 8. Протокол честно описывает, что это стресс, а не измерение.
assert 'Краш-тест · все ядра + память' in summary
assert 'не измерение производительности' in summary
assert 'троттлинг во время теста не является неисправностью' in summary

print('краш-тест: пределы, подтверждение, остановка и протокол на месте')
sys.exit(0)
