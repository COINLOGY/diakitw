"""Server-list layout contract; native geometry is checked on macOS CI."""
from pathlib import Path
import unittest
root = Path(__file__).resolve().parents[1]
view = (root / 'Sources/macdir/ServerPanel.swift').read_text()
core = (root / 'Sources/MacdirCore/ServerTelemetry.swift').read_text()
row = view.split('private struct ServerFleetRow:', 1)[1].split('private struct ServerAddSheet:', 1)[0]

class FleetCompactLayout(unittest.TestCase):
    def test_four_square_mini_gauges_fill_row_before_network(self):
        self.assertIn('GeometryReader { geometry in', row)
        self.assertIn('let side = min(', row)
        self.assertIn('.frame(width: side, height: side)', row)
        self.assertIn('NeedleGauge(fraction: fraction, neutral: direction != nil, tickLabels: [],', row)
        self.assertIn('directionColor: direction ?? InstrumentTheme.lime,', row)
        self.assertIn('gutter: 8, needleBase: 8, thinArc: true)', row)
        # Компактный прибор: дуга 6 pt, раскраска по диапазонам и крупная
        # стрелка того же диапазона с тёмной подложкой — как в прежних версиях.
        face = (root / 'Sources/macdir/NeedleGauge.swift').read_text()
        start = face.index('if thinArc {')
        thin = face[start:face.index('return', start)]
        self.assertIn('lineWidth: 6, lineCap: .butt)', thin)
        self.assertIn('color(f).opacity(fraction == nil ? 0.22 : 0.9)', thin)
        self.assertIn('style: StrokeStyle(lineWidth: 4.5, lineCap: .round)', thin)
        self.assertIn('Color(red: 0.04, green: 0.07, blue: 0.11)', thin)
        self.assertIn('} else if !thinArc {', face, 'подпись «Н/Д» не должна рисоваться поверх компактной шкалы')
        # Compact cards must shrink the label gutter, otherwise `height - 44`
        # collapses the radius and the needle is not drawn at all.
        face = (root / 'Sources/macdir/NeedleGauge.swift').read_text()
        self.assertIn('var gutter: Double = 44', face)
        self.assertIn('var needleBase: Double = 16', face)
        for label in ('CPU', 'RAM', 'SWAP', 'Диск /', 'Приём ↓', 'Отдача ↑'):
            self.assertIn(f'fleetGauge("{label}"', row)
        self.assertIn('shortRate(', row)
        self.assertIn('compact: true', row)
        self.assertIn('detail: coreCount(cores)', row)
        # Ядра и полные объёмы приходят суточным замером: строка списка обязана
        # брать их из кэша характеристик, иначе на приборах «ядер: Н/Д».
        self.assertIn('let hardware: ServerTelemetry?', row)
        self.assertIn('hardware: model.hardwareCache.snapshot(config)', view)
        self.assertIn('let cores = sample?.cpuCount ?? hardware?.cpuCount', row)
        self.assertIn('let memoryTotal = sample?.memoryTotal ?? hardware?.memoryTotal', row)
        self.assertIn('let diskTotal = sample?.diskTotal ?? hardware?.diskTotal', row)
        # Пик трафика печатается по своему направлению, а не общий.
        self.assertIn('shortRate(rxPeaks.max())', row)
        self.assertIn('shortRate(txPeaks.max())', row)
        self.assertIn('detail: gibPair(', row)
        self.assertIn('drawChartGrid(context, size: size)', view)
        # The two charts start after the six dials, shifted right by a spacer.
        self.assertIn('Spacer(minLength: 14)', row)
        self.assertLess(row.index('Отдача ↑'), row.index('Spacer(minLength: 14)'))
        self.assertLess(row.index('Spacer(minLength: 14)'), row.index('ServerLoadActivity('))
        # Trend lines are smoothed curves through the real samples, not a polyline.
        self.assertIn('func smoothPath', view)
        # Монотонная кубика без перехлёста: кривая не выходит за соседние точки.
        self.assertIn('path.addCurve(to: CGPoint(x: points[index + 1].x, y: clamp(points[index + 1].y)),', view)
        self.assertIn('tangent[index] = slope[index - 1] * slope[index] <= 0 ? 0', view)
        self.assertIn('dropToZero', view)
        # Сплошная линия от нуля: до первого замера и после последнего участок
        # идёт по базовой линии, пустых мест на графике нет.
        # Края держат крайние замеры: слева первое значение, справа последнее.
        self.assertIn('pts.insert(CGPoint(x: 0, y: firstSampleY), at: 0)', view)
        self.assertIn('pts.append(CGPoint(x: Double(size.width), y: lastSampleY))', view)
        # Разрыв на графике нагрузки — пунктир, а не провал к половине пика:
        # провал читается как «величина упала», хотя сервер просто не ответил.
        self.assertIn('style: StrokeStyle(lineWidth: 1, dash: [3, 3])', view)
        self.assertIn('let cpuSegments = chartSeriesSegments(readings', view)
        self.assertIn('let memorySegments = chartSeriesSegments(readings', view)
        # Сеть по-прежнему сажает пропуск на половину своего пика.
        self.assertIn('min(1, (seriesPeak / 2) / scale)', view)
        self.assertNotIn('path.addLine(to: position)', view)
        self.assertIn('ServerNetworkActivity(', row)
        self.assertIn('.frame(maxWidth: .infinity)', row)

    def test_chart_uses_real_bounded_traffic_samples_and_hides_stale(self):
        self.assertIn('trafficHistory', core)
        # История ограничена часом по времени, а не 121 точкой: иначе на 5-секундном
        # опросе диапазон «60 мин» физически нечего было показывать.
        self.assertIn('public static let historyWindow: Double = 3600', core)
        self.assertIn('public static let historyLimit = 720', core)
        self.assertIn('ServerState.trim(trafficHistory', core)
        self.assertNotIn('suffix(121)', core)
        self.assertIn('trafficHistory.append(nil)', core)
        self.assertIn('$0?.hasMeasurement == true', row)
        self.assertIn('point.follows(previous)', row)
        self.assertIn('sample.sampledAt', core)
        self.assertIn('state.current(now: now)', row)
        self.assertIn('Нет свежих данных сети', row)
        self.assertIn('Canvas {', row)
        self.assertIn('context.fill(Path(ellipseIn:', row)

    def test_load_history_uses_timestamps_and_period_not_poll_indices(self):
        self.assertIn("public enum ServerHistoryRange:", core)
        self.assertIn("public struct ServerLoadPoint", core)
        self.assertIn("percent: sample.cpuPercent, memory: sample.memoryPercent", core)
        self.assertIn("public func load(in range: ServerHistoryRange, now: Double)", core)
        self.assertIn("public func traffic(in range: ServerHistoryRange, now: Double)", core)

    def test_fleet_and_detail_show_load_before_network_with_visible_period(self):
        fleet = row.split("private struct ServerFleetRow:", 1)[-1].split("private struct ServerNetworkActivity:", 1)[0]
        self.assertIn("ServerLoadActivity(", fleet)
        self.assertLess(fleet.index("ServerLoadActivity("), fleet.index("ServerNetworkActivity("))
        self.assertIn("Период истории", view)
        self.assertIn("ForEach(ServerHistoryRange.allCases", view)
        detail = view.split("private struct ServerHostPanel:", 1)[1]
        self.assertLess(detail.index("ServerLoadActivity("), detail.index("ServerNetworkActivity("))
        self.assertIn("История · CPU и память", view)
        self.assertIn('"Память " + memory', view)

    def test_polling_keeps_running_in_background(self):
        # История для графиков должна копиться и без фокуса: опрос стартует один
        # раз при появлении окна и не выключается ни на смене раздела, ни при
        # потере активности — пока включён сбор в фоне.
        self.assertIn('.onAppear { servers.setVisible(true) }', view)
        self.assertEqual(view.count('servers.setVisible(false)'), 1)
        self.assertIn('willTerminateNotification)) { _ in servers.setVisible(false) }', view)
        self.assertNotIn('onDisappear { servers.setVisible(false) }', view)
        self.assertIn('beginActivity', view)
        self.assertIn('Опрос идёт и в фоне', view)
        # Пауза по неактивности осталась, но только для режима без фонового сбора.
        self.assertIn('setAppActive(false)', view)
        self.assertIn('continuous || self.appActive', view)

    def test_refresh_interval_and_ssh_reuse(self):
        # 5/10/20/30/60 с, обе настройки переживают перезапуск.
        self.assertIn('static let intervalChoices = [5, 10, 20, 30, 60]', view)
        self.assertIn('UserDefaults.standard.set(value, forKey: "server.refreshInterval")', view)
        self.assertIn('UserDefaults.standard.set(value, forKey: "server.backgroundCollecting")', view)
        self.assertIn('.seconds(interval)', view)
        # До 30 с включительно соединение переиспользуется, выше — нет.
        self.assertIn('var usesMultiplexing: Bool { refreshInterval <= 30 }', view)
        self.assertIn('usesMultiplexing ? (try? ServerMultiplex.controlPath(for: config)) : nil', view)
        sampler = (root / 'Sources/MacdirCore/ServerSampler.swift').read_text()
        self.assertIn('"-oControlMaster=auto", "-oControlPath=" + controlPath, "-oControlPersist=120"', sampler)
        self.assertIn('"-oControlMaster=no", "-oControlPath=none"', sampler)
        self.assertIn('path.utf8.count <= 100', sampler)

    def test_native_geometry_checks_both_server_rows(self):
        renderer = (root / 'Tests/render_layout.swift').read_text()
        instrument = (root / 'Tests/check_layout.py').read_text()
        self.assertIn('for server in servers.configs {', renderer)
        self.assertIn('fleet-" + config.id + "-', instrument)
        self.assertIn('prefix + "load"', renderer)
        self.assertIn("for chart in ['load', 'network']:", instrument)

if __name__ == '__main__':
    unittest.main()
