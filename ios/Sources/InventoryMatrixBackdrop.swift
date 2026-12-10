import SwiftUI

/// A scan-only backdrop. The columns are drawn live, not a repeating video.
struct InventoryMatrixBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.scenePhase) private var scenePhase

    private let symbols = Array("01:\u{30A2}\u{30AB}\u{30B5}\u{30BF}\u{30CA}\u{30CF}\u{30DE}\u{30E4}\u{30E9}\u{30EF}\u{30FC}\u{30F2}\u{30F3}")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0, paused: reduceMotion || reduceTransparency || scenePhase != .active)) { timeline in
            Canvas { base, size in
                let width = Double(size.width)
                let height = Double(size.height)
                guard width > 0, height > 0, !reduceTransparency else { return }
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let columnCount = max(1, min(56, Int(width / 13)))
                let rowHeight = 15.0
                let rowCount = Int(height / rowHeight) + 2
                let glyphColor = Color(red: 0.16, green: 1, blue: 0.28)
                let headColor = Color(red: 0.72, green: 1, blue: 0.77)
                let glyphs = symbols.map { symbol in
                    base.resolve(Text(String(symbol)).font(.system(size: 13, weight: .medium, design: .monospaced)).foregroundColor(glyphColor))
                }
                let heads = symbols.map { symbol in
                    base.resolve(Text(String(symbol)).font(.system(size: 13, weight: .semibold, design: .monospaced)).foregroundColor(headColor))
                }
                var context = base
                for column in 0..<columnCount {
                    let x = (Double(column) + 0.5) * width / Double(columnCount)
                    let speed = Double(30 + (column * 17) % 42)
                    let seed = column * 37 + 11
                    let period = Double(18 + seed % 13) * rowHeight
                    let fall = (time * speed + Double(seed) * 19).truncatingRemainder(dividingBy: period)
                    let subRow = fall.truncatingRemainder(dividingBy: rowHeight)
                    let phase = Int(fall / rowHeight)
                    for row in 0..<rowCount {
                        let y = Double(row - 1) * rowHeight + subRow
                        let delta = (fall - y).truncatingRemainder(dividingBy: period)
                        let distance = delta < 0 ? delta + period : delta
                        let glow = max(0, 1 - distance / (period * 0.72))
                        let index = (column * 23 + row * 13 + phase * 7) % glyphs.count
                        let isHead = distance < rowHeight
                        let level = (0.18 + glow * 0.58) * (column.isMultiple(of: 4) ? 0.66 : 1)
                        context.opacity = isHead ? min(0.95, level + 0.14) : level
                        context.draw(isHead ? heads[index] : glyphs[index], at: CGPoint(x: x, y: y))
                    }
                }
            }
        }
        .background(Color(red: 0.006, green: 0.022, blue: 0.011))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
