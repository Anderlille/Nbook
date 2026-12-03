import NodeSeekCore
import SwiftUI

/// A fenced block, drawn the way the site draws it: the type shrinks until the widest line fits the
/// column. The size is computed from the content instead of being guessed by `ViewThatFits`, which
/// kept picking a size that did not actually fit and left the report cut off on the right.
struct MarkdownCodeBlock: View {
    private let runs: [ANSIRun]
    private let isTerminal: Bool
    /// Widest line measured in monospace columns; a CJK glyph counts as two.
    private let columns: Int
    @State private var width: CGFloat = 0

    init(text: String) {
        isTerminal = text.contains("\u{1B}")
        runs = ANSIText.parse(text)
        columns = Self.widestLine(runs)
    }

    var body: some View {
        // The computed size normally fits, but a fixed-size text would spill out of the bubble if
        // the estimate is off; the scroller keeps it inside whatever the card can give.
        ScrollView(.horizontal) {
            Text(attributed(fontSize))
                .foregroundStyle(isTerminal ? Color(white: 0.9) : .primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: true)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, alignment: .leading)
            .background(widthReader)
            .padding(10)
            .background(isTerminal ? Color(white: 0.1) : Color.seekTray.opacity(0.65), in: .rect(cornerRadius: 12))
    }

    private var widthReader: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { width = proxy.size.width }
                .onChange(of: proxy.size.width) { _, new in width = new }
        }
    }

    /// Monospaced glyphs advance by roughly 0.6 em, so the widest line divided into the available
    /// width gives the largest size that still fits on one line.
    private var fontSize: CGFloat {
        // The first pass has no width yet; start small so the block never spills out of the card
        // before the real measurement lands.
        guard width > 40, columns > 0 else { return 6 }
        let usable = width - 20
        let fitted = usable / (CGFloat(columns) * 0.62)
        return min(12, max(5, fitted))
    }

    private func attributed(_ size: CGFloat) -> AttributedString {
        let base = Font.system(size: size, design: .monospaced)
        var content = AttributedString()
        for run in runs {
            var part = AttributedString(run.text)
            var runFont = base
            if run.style.bold { runFont = runFont.bold() }
            if run.style.italic { runFont = runFont.italic() }
            part.font = runFont
            if let color = run.style.foreground { part.foregroundColor = Self.color(color) }
            if let color = run.style.background { part.backgroundColor = Self.color(color) }
            if run.style.underlined { part.underlineStyle = .single }
            content.append(part)
        }
        return content
    }

    /// The longest line in columns, counting a wide glyph as two.
    private static func widestLine(_ runs: [ANSIRun]) -> Int {
        var widest = 0
        var current = 0
        for run in runs {
            for character in run.text {
                if character == "\n" {
                    widest = max(widest, current)
                    current = 0
                } else {
                    current += character.unicodeScalars.first.map { $0.properties.isIdeographic } == true ? 2 : 1
                }
            }
        }
        return max(widest, current)
    }

    private static func color(_ color: ANSIColor) -> Color {
        switch color {
        case .rgb(let red, let green, let blue):
            return Color(red: Double(min(max(red, 0), 255)) / 255,
                  green: Double(min(max(green, 0), 255)) / 255,
                  blue: Double(min(max(blue, 0), 255)) / 255)
        case .indexed(let index):
            if (0..<16).contains(index) {
                let palette: [UInt32] = [0x202020, 0xD84A4A, 0x62B85C, 0xD2AF4B, 0x658DDF, 0xBD70CF, 0x4DB8BD, 0xDDDDDD,
                                         0x777777, 0xFF7777, 0x8ADC80, 0xF4D77B, 0x8BB5FF, 0xE59AF5, 0x86E2E6, 0xFFFFFF]
                let hex = palette[index]
                return Color(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
            }
            if (16..<232).contains(index) {
                let value = index - 16
                let levels = [0, 95, 135, 175, 215, 255]
                return Self.color(.rgb(levels[value / 36], levels[(value / 6) % 6], levels[value % 6]))
            }
            if (232..<256).contains(index) {
                return Color(white: Double(8 + (index - 232) * 10) / 255)
            }
            return Color(white: 0.9)
        }
    }
}
