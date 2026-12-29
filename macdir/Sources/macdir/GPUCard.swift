import SwiftUI
import MacdirCore

struct GPUCard: View {
 let cards: [GPUReading]
 var square = false
 var history: [Double?] = []
 @State private var showDetails = false

 var body: some View {
  let active = cards.max { $0.percent < $1.percent }
  let info = cards.map(\.details).joined(separator: "\n")
  let subtitle = active?.name ?? "Нет замера"
  Button { showDetails.toggle() } label: {
   GaugeTile(symbol: "display", title: "GPU", value: MetricPresentation.percent(active?.percent),
             detail: subtitle,
             fraction: GaugeScale.fraction(active?.percent, maximum: 100),
             tickLabels: square ? nil : [], explanation: info, square: square,
             sensorLine: active?.sensors ?? "")
  }
  .buttonStyle(.plain)
  .popover(isPresented: $showDetails) {
   VStack(alignment: .leading, spacing: 10) {
    Text("GPU · максимальная загрузка").font(.headline)
    ForEach(cards.indices, id: \.self) { i in
     Text(cards[i].details).font(.system(.body, design: .monospaced))
      .fixedSize(horizontal: false, vertical: true)
    }
    if cards.isEmpty { Text("Нет свежих данных") }
    if history.count > 1 {
     Text("Последние замеры · 0–100 %").font(.caption)
     Canvas { context, size in
      var path = Path()
      var connected = false
      for (i, load) in history.enumerated() {
       guard let load else { connected = false; continue }
       let point = CGPoint(x: size.width * CGFloat(i) / CGFloat(history.count - 1),
                           y: size.height * CGFloat(1 - load / 100))
       if connected { path.addLine(to: point) } else { path.move(to: point) }
       connected = true
      }
      context.stroke(path, with: .color(.purple), lineWidth: 2)
     }.frame(height: 75).background(Color.secondary.opacity(0.08))
    }
   }.padding(16).frame(width: 350)
  }
 }
}
