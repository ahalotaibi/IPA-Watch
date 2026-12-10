import SwiftUI

/// A local backdrop for the inventory preview, independent of the selected app theme.
struct InventoryMatrixBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    private let symbols = Array("01ｱｲｳｴｵｶｷｹｺ")

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: reduceMotion || scenePhase != .active)) { timeline in
            Canvas { context, size in
                let width = Double(size.width)
                let height = Double(size.height)
                guard width > 0, height > 0 else { return }
                let time = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
                let columns = max(1, Int(width / 27))
                let band = height + 128
                for column in 0..<columns {
                    let x = (Double(column) + 0.5) * width / Double(columns)
                    let offset = Double((column * 37 + 11) % 101) * band / 101
                    let speed = Double(9 + (column * 7) % 9)
                    let head = (time * speed + offset).truncatingRemainder(dividingBy: band)
                    for trail in 0..<9 {
                        var y = head - Double(trail * 15)
                        if y < 0 { y += band }
                        guard y <= height + 8 else { continue }
                        let opacity = (0.35 - Double(trail) * 0.033) * (column.isMultiple(of: 3) ? 0.68 : 1.0)
                        let glyph = symbols[(column * 7 + trail * 3) % symbols.count]
                        context.draw(Text(String(glyph))
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(Color(red: 0.31, green: 0.86, blue: 0.58).opacity(opacity)),
                            at: CGPoint(x: x, y: y))
                    }
                }
            }
        }
        .background(LinearGradient(colors: [
            Color(red: 0.018, green: 0.062, blue: 0.045),
            Color(red: 0.012, green: 0.033, blue: 0.026),
            Color(red: 0.024, green: 0.076, blue: 0.053)
        ], startPoint: .top, endPoint: .bottom))
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
