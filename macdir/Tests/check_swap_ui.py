from pathlib import Path
import unittest
root=Path(__file__).resolve().parents[1]
class SwapUI(unittest.TestCase):
 def test_swap_after_memory(self):
  text=(root/'Sources/macdir/main.swift').read_text()
  self.assertIn('title: "SWAP"',text)
  self.assertLess(text.index('title: "ПАМЯТЬ"'),text.index('title: "SWAP"'))
  dashboard=text.split('private func dashboard(viewport: CGSize)',1)[1]
  self.assertLess(dashboard.index('compactResources(viewportWidth:'),dashboard.index('compactNetwork'))
  resources=text.split('private func compactResources(',1)[1].split('private var compactNetwork:',1)[0]
  self.assertLess(resources.index('title: "SWAP"'),resources.index('diskGauge'))
  self.assertNotIn('ForEach(model.snapshot.networks) { net in',text)
 def test_swap_dial_on_both_panels(self):
  # Дашборд «Этот Mac»: прибор SWAP рисуется дугой, доля и подсказка в одной строке.
  main=(root/'Sources/macdir/main.swift').read_text()
  for card in [line for line in main.splitlines() if 'title: "SWAP"' in line]:
   self.assertNotIn('amountOnly: true', card)
   self.assertIn('fraction: GaugeScale.fraction(', card)
   self.assertIn('explanation: MetricPresentation.swapExplanation', card)
   self.assertTrue('utilization(' in card or 'measuredPercent(' in card)
   self.assertTrue('usedTotal(' in card or 'measuredPair(' in card)
  # Карточка парка и панель сервера: те же правила для прибора SWAP.
  panel=(root/'Sources/macdir/ServerPanel.swift').read_text()
  # Карточка парка: прибор компактный, вместо подсказки — объём под числом.
  fleet=panel[panel.index('fleetGauge("SWAP", measuredPercent(sample?.swapUsed, sample?.swapTotal)'):]
  fleet=fleet[:fleet.index('fleetGauge("Диск /",')]
  self.assertNotIn('amountOnly: true', fleet)
  self.assertIn('GaugeScale.fraction(sample?.swapUsed, maximum: sample?.swapTotal)', fleet)
  self.assertIn('detail: gibPair(sample?.swapUsed, sample?.swapTotal)', fleet)
  # Панель сервера: крупный прибор с подсказкой о смысле swap.
  gauge=panel[panel.index('GaugeTile(symbol: "arrow.left.arrow.right", title: "SWAP"'):]
  gauge=gauge[:gauge.index('GaugeTile(symbol: "internaldrive"')]
  self.assertNotIn('amountOnly: true', gauge)
  self.assertIn('GaugeScale.fraction(sample?.swapUsed, maximum: sample?.swapTotal)', gauge)
  self.assertIn('explanation: MetricPresentation.swapExplanation', gauge)
  # Компактные виды: где SWAP показан, он тоже считается долей от объёма.
  self.assertGreaterEqual(panel.count('GaugeScale.fraction(m.swapUsed, maximum: m.swapTotal)'), 3)
  self.assertNotIn('swapUsed, maximum: nil', panel)
 def test_swap_total_from_os(self):
  text=(root/'Sources/MacdirCore/Resources.swift').read_text()
  self.assertIn('s.swapTotal = Int64(swap.xsu_total)',text)
if __name__=='__main__': unittest.main()
