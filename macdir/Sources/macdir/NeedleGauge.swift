import SwiftUI
import MacdirCore

enum InstrumentTheme {
 static func adaptive(_ dark: NSColor, _ light: NSColor) -> Color {
  Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
 }
 static let lime = adaptive(NSColor(red: 0.65, green: 0.90, blue: 0.25, alpha: 1), NSColor(red: 0.25, green: 0.43, blue: 0.05, alpha: 1))
 static let cyan = adaptive(NSColor(red: 0.25, green: 0.75, blue: 1, alpha: 1), NSColor(red: 0.02, green: 0.38, blue: 0.55, alpha: 1))
 static let red = adaptive(NSColor(red: 1, green: 0.35, blue: 0.38, alpha: 1), NSColor(red: 0.72, green: 0.12, blue: 0.18, alpha: 1))
 /// Занятая память на графике нагрузки: третий акцент, отличный и от CPU, и от сети.
 static let amber = adaptive(NSColor(red: 1, green: 0.72, blue: 0.24, alpha: 1), NSColor(red: 0.62, green: 0.38, blue: 0.02, alpha: 1))
 static let panel = Color(nsColor: NSColor(name: nil) { appearance in
  appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
   ? NSColor(red: 0.12, green: 0.15, blue: 0.18, alpha: 1)
   : NSColor(red: 0.94, green: 0.96, blue: 0.97, alpha: 1)
 })
}

func gaugeColor(_ fraction: Double?, battery: Bool = false) -> Color {
 switch battery ? GaugeScale.batteryBand(fraction) : GaugeScale.band(fraction) {
 case .green: return InstrumentTheme.lime
 case .blue: return InstrumentTheme.cyan
 case .red: return InstrumentTheme.red
 case .unknown: return .secondary
 }
}

struct InstrumentNeedle: Shape {
 var fraction: Double
 var gutter: Double = 44
 var needleBase: Double = 16
  var animatableData: Double {
  get { fraction }
  set { fraction = newValue }
 }
 func path(in rect: CGRect) -> Path {
  let points = GaugeGeometry(width: rect.width, height: rect.height, gutter: gutter, needleBase: needleBase).needlePoints(fraction: fraction)
  var path = Path()
  if let first = points.first {
   path.move(to: first)
   for point in points.dropFirst() { path.addLine(to: point) }
   path.closeSubpath()
  }
  return path
 }
}

struct NeedleGauge: View {
 let fraction: Double?
 var battery = false
 var neutral = false
 var upperLabel = "100%"
 var tickLabels: [String]? = nil
 var directionColor: Color = InstrumentTheme.lime
 /// 44/16 keep the full dial unchanged; compact cards shrink the label gutter
 /// and the needle hub so the radius stays large enough to draw a needle.
 var gutter: Double = 44
 var needleBase: Double = 16
 /// Узкая дуга и крупная белая стрелка: в маленькой карточке парка широкая
 /// сегментная шкала сливается в пятно и стрелка теряется.
 var thinArc = false
 private var labels: [String] {
  if let tickLabels { return tickLabels }
  if neutral { return ["0", "5", String(upperLabel.split(separator: " ").first ?? "10")] }
  return ["0%", "50%", "100%"]
 }
 @Environment(\.accessibilityReduceMotion) private var reduceMotion
 private func color(_ f: Double) -> Color {
  neutral ? directionColor : gaugeColor(f, battery: battery)
 }
 var body: some View {
  GeometryReader { geo in
   let geometry = GaugeGeometry(width: geo.size.width, height: geo.size.height, gutter: gutter, needleBase: needleBase)
   let radius = geometry.radius
   let center = geometry.center
   ZStack(alignment: .topLeading) {
    Canvas { context, _ in
     if thinArc {
      // Шкала раскрашена по диапазонам, как в прежних приборах: зелёный — норма,
      // синий — внимание, красный — перегруз. Дуга 6 pt без делений, стрелка
      // крупная и того же цвета, но с тёмной подложкой, чтобы не сливаться.
      for i in 0..<40 {
       let f = Double(i) / 40
       var arc = Path()
       arc.addArc(center: center, radius: radius,
                  startAngle: .degrees(GaugeScale.angle(fraction: f)),
                  endAngle: .degrees(GaugeScale.angle(fraction: f + 0.021)), clockwise: false)
       context.stroke(arc, with: .color(color(f).opacity(fraction == nil ? 0.22 : 0.9)),
                      style: StrokeStyle(lineWidth: 6, lineCap: .butt))
      }
      if let fraction, fraction.isFinite, (0...1).contains(fraction) {
       let angle = GaugeScale.angle(fraction: fraction) * .pi / 180
       var needle = Path()
       needle.move(to: CGPoint(x: center.x - cos(angle) * 7, y: center.y - sin(angle) * 7))
       needle.addLine(to: CGPoint(x: center.x + cos(angle) * (radius - 2),
                                  y: center.y + sin(angle) * (radius - 2)))
       context.stroke(needle, with: .color(Color(red: 0.04, green: 0.07, blue: 0.11)),
                      style: StrokeStyle(lineWidth: 6.4, lineCap: .round))
       context.stroke(needle, with: .color(color(fraction)),
                      style: StrokeStyle(lineWidth: 4.5, lineCap: .round))
       let hub = Path(ellipseIn: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))
       context.fill(hub, with: .color(color(fraction)))
       context.stroke(hub, with: .color(Color(red: 0.04, green: 0.07, blue: 0.11)), lineWidth: 1.2)
      }
      return
     }
     for i in 0..<40 {
      let f = Double(i) / 40
      var arc = Path()
      arc.addArc(center: center, radius: radius, startAngle: .degrees(GaugeScale.angle(fraction: f)), endAngle: .degrees(GaugeScale.angle(fraction: f + 0.021)), clockwise: false)
      context.stroke(arc, with: .color(color(f).opacity(fraction == nil ? 0.22 : 0.9)), style: StrokeStyle(lineWidth: 8 * 7 / 9, lineCap: .butt))
     }
     for i in 0...10 {
      let angle = GaugeScale.angle(fraction: Double(i) / 10) * .pi / 180
      let inner = radius - (i % 5 == 0 ? 13 : 9)
      var tick = Path()
      tick.move(to: CGPoint(x: center.x + cos(angle) * inner, y: center.y + sin(angle) * inner))
      tick.addLine(to: CGPoint(x: center.x + cos(angle) * (radius - 5), y: center.y + sin(angle) * (radius - 5)))
      context.stroke(tick, with: .color(.primary.opacity(i % 5 == 0 ? 0.85 : 0.5)), lineWidth: i % 5 == 0 ? 1.5 : 1)
     }
    }
    if !thinArc, let fraction, fraction.isFinite, (0...1).contains(fraction) {
     InstrumentNeedle(fraction: fraction, gutter: gutter, needleBase: needleBase).fill(color(fraction))
      .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: fraction)
     Circle().fill(Color(red: 0.078, green: 0.102, blue: 0.129))
      .overlay(Circle().strokeBorder(color(fraction), lineWidth: 1.5))
      .frame(width: 8, height: 8).position(center)
    } else if !thinArc {
     // В компактном режиме стрелка своя: подпись «Н/Д» здесь не нужна и
     // раньше рисовалась поверх шкалы.
     Text("Н/Д").font(.caption).foregroundStyle(.secondary).position(x: center.x, y: center.y - 18)
    }
    if labels.count == 3 { ForEach(0..<3) { i in
     let box = geometry.labelBox(i)
     Text(labels[i]).font(.system(size: 10, weight: .semibold, design: .monospaced))
      .lineLimit(1).minimumScaleFactor(0.75)
      .frame(width: box.width, height: box.height)
      .position(x: box.midX, y: box.midY)
    } }
   }.foregroundStyle(.primary.opacity(0.85))
  }.accessibilityHidden(true)
 }
}

struct GaugeTile: View {
 let symbol: String
 let title: String
 let value: String
 let detail: String
 let fraction: Double?
 var battery = false
 var neutral = false
 var upperLabel = "100%"
 var networkRate: Double?
 var networkDirection = "↓"
 var tickLabels: [String]? = nil
 var directionColor: Color = InstrumentTheme.lime
 var amountOnly = false
 var explanation: String?
 var square = false
 var sensorLine: String = ""

 @ViewBuilder private var caption: some View {
  if sensorLine.isEmpty {
   Text(detail).lineLimit(2)
  } else {
   VStack(alignment: square ? .center : .leading, spacing: 0) {
    Text(detail).lineLimit(1).minimumScaleFactor(0.75).truncationMode(.middle)
    Text(sensorLine).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
   }.font(.system(size: 9))
  }
 }

 @ViewBuilder private var dial: some View {
  if amountOnly {
   Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(.secondary)
  } else {
   NeedleGauge(fraction: fraction, battery: battery, neutral: neutral, upperLabel: upperLabel,
               tickLabels: tickLabels, directionColor: directionColor)
  }
 }

 private var network: NetworkPresentation { NetworkPresentation(networkRate) }

 private var squareTile: some View {
    // Без геометрической обёртки: она схлопывается до идеальных 10×10, если у
    // ячейки нет аспекта. Высота задана явно, карточка заполняет ячейку.
    VStack(spacing: 0) {
     dial.frame(maxWidth: 220).frame(height: 88)
     Label(title, systemImage: symbol).font(.system(size: 11, weight: .semibold))
      .foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
     if neutral {
      NetworkRateValue(value: networkRate, direction: networkDirection, size: 16)
       .foregroundStyle(network.available ? directionColor : Color.secondary)
     } else {
      Text(value).font(.system(size: 26, weight: .semibold, design: .rounded))
       .foregroundStyle(gaugeColor(fraction, battery: battery))
       .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
     }
     caption.font(.system(size: 10)).foregroundStyle(.secondary)
      .multilineTextAlignment(.center).frame(height: 20, alignment: .top)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
 }

 private var wideTile: some View {
    HStack(spacing: 4) {
     VStack(alignment: .leading, spacing: 5) {
      Label(title, systemImage: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.75)
      if neutral {
       NetworkRateValue(value: networkRate, direction: networkDirection, size: 16)
        .foregroundStyle(network.available ? directionColor : Color.secondary)
      } else {
       Text(value).font(.system(size: 22, weight: .semibold, design: .rounded))
        .foregroundStyle(gaugeColor(fraction, battery: battery)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
      }
      caption.font(.system(size: 10)).foregroundStyle(.secondary).frame(minHeight: 22, alignment: .topLeading)
     }.frame(maxWidth: .infinity, alignment: .leading)
     dial.frame(width: 100, height: 88)
    }.frame(maxWidth: .infinity, alignment: .leading).frame(height: 88).padding(12)
 }

 private var spokenValue: String {
  var text = value + ". " + detail
  if !sensorLine.isEmpty { text += ". " + sensorLine }
  if fraction == nil { text += ". Шкала недоступна" }
  return text
 }

 var body: some View {
  Group {
   if square { squareTile } else { wideTile }
  }.background(InstrumentTheme.panel, in: RoundedRectangle(cornerRadius: 14))
   .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.06)))
   .accessibilityElement(children: .ignore)
   .accessibilityLabel(title)
   .accessibilityValue(spokenValue)
   .help(explanation ?? detail)
 }
}
