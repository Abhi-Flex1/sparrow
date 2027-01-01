import SwiftUI
import AppKit
import Charts

// MARK: - Strata Design Tokens (exact match to Sparrow's panel/index.html)

enum Strata {
    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xFF) / 255.0,
                green: CGFloat((hex >> 8) & 0xFF) / 255.0,
                blue: CGFloat(hex & 0xFF) / 255.0,
                alpha: 1.0
            )
        })
    }

    static let bg         = adaptive(light: 0xF7F8FA, dark: 0x0F1114)
    static let card       = adaptive(light: 0xFFFFFF, dark: 0x171A1F)
    static let line       = adaptive(light: 0xE7E9EE, dark: 0x262A31)
    static let line2      = adaptive(light: 0xEEF0F3, dark: 0x1F2329)
    static let text       = adaptive(light: 0x16181D, dark: 0xECEEF2)
    static let muted      = adaptive(light: 0x6B7180, dark: 0x9399A6)
    static let faint      = adaptive(light: 0xA3A8B4, dark: 0x5D6370)
    static let accent     = adaptive(light: 0x1AA874, dark: 0x2FC28A)
    static let accentSoft = adaptive(light: 0xE6F6EF, dark: 0x14382B)
    static let blue       = adaptive(light: 0x3B82F6, dark: 0x5B9DFF)
    static let blueSoft   = adaptive(light: 0xE8F0FE, dark: 0x172A45)
    static let warn       = adaptive(light: 0xD99A1B, dark: 0xE8B04A)
    static let warnSoft   = adaptive(light: 0xFBF1DC, dark: 0x3A2E14)
    static let bad        = adaptive(light: 0xE0524C, dark: 0xFF6B6B)
    static let badSoft    = adaptive(light: 0xFCEBEA, dark: 0x3D1C1C)
}

extension RunPhase {
    var color: Color {
        switch self {
        case .unloaded, .offline: return Strata.faint
        case .loading, .reading: return Strata.blue
        case .unloading, .queued: return Strata.warn
        case .error: return Strata.bad
        case .idle: return Strata.muted
        case .generating: return Strata.accent
        }
    }

    var pillBackground: Color {
        switch self {
        case .loading, .reading: return Strata.blueSoft
        case .generating: return Strata.accentSoft
        case .unloading, .queued: return Strata.warnSoft
        case .error: return Strata.badSoft
        case .idle, .unloaded, .offline: return Strata.bg
        }
    }

    var pillTextColor: Color {
        switch self {
        case .idle: return Strata.text
        case .unloaded, .offline: return Strata.faint
        default: return color
        }
    }

    var pillBorderColor: Color {
        switch self {
        case .idle, .unloaded, .offline: return Strata.line
        default: return .clear
        }
    }

    var symbol: String {
        switch self {
        case .unloaded: return "circle"
        case .offline: return "wifi.slash"
        case .loading, .unloading: return "arrow.triangle.2.circlepath"
        case .error: return "exclamationmark.triangle.fill"
        case .idle: return "checkmark.circle.fill"
        case .queued: return "clock"
        case .reading: return "doc.text.magnifyingglass"
        case .generating: return "waveform"
        }
    }
}

// MARK: - Window Drag Handle (keeps hidden-titlebar header natively draggable)

struct WindowDragArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        DraggableNSView()
    }
    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class DraggableNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

// MARK: - Strata Button Styles

struct StrataPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, compact ? 14 : 18)
            .padding(.vertical, compact ? 6 : 7.5)
            .background(
                RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                    .fill(Strata.accent.opacity(configuration.isPressed ? 0.85 : 1.0))
            )
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

struct StrataSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var colorScheme
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(Strata.text)
            .padding(.horizontal, compact ? 12 : 16)
            .padding(.vertical, compact ? 5.5 : 7)
            .background(
                RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                    .fill(configuration.isPressed ? Strata.bg : Strata.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                    .strokeBorder(Strata.line, lineWidth: 1)
            )
            .shadow(color: colorScheme == .light ? .black.opacity(0.04) : .clear, radius: 3, y: 1)
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

struct StrataDangerButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var compact = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12.5 : 13.5, weight: .semibold))
            .foregroundStyle(Strata.bad)
            .padding(.horizontal, compact ? 13 : 16)
            .padding(.vertical, compact ? 5.5 : 7)
            .background(
                RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                    .fill(Strata.badSoft.opacity(configuration.isPressed ? 0.8 : 1.0))
            )
            .overlay(
                RoundedRectangle(cornerRadius: compact ? 10 : 12, style: .continuous)
                    .strokeBorder(Strata.bad.opacity(0.65), lineWidth: 1)
            )
            .opacity(isEnabled ? 1.0 : 0.45)
    }
}

// MARK: - Strata Primitives

struct StrataBadge: View {
    let text: String
    var fg: Color = Strata.accent
    var bg: Color = Strata.accentSoft

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .bold))
            .foregroundStyle(fg)
            .padding(.horizontal, 8)
            .padding(.vertical, 2.5)
            .background(bg, in: Capsule())
    }
}

struct PhaseBadge: View {
    let phase: RunPhase
    var lang: AppLang = .en
    var label: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(phase == .idle ? Strata.accent : phase.color)
                .frame(width: 7, height: 7)
            Text(label ?? phase.title(lang: lang))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(phase.pillTextColor)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(phase.pillBackground, in: Capsule())
        .overlay(Capsule().strokeBorder(phase.pillBorderColor, lineWidth: 1))
    }
}

struct StrataCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    var padding: CGFloat = 18
    var radius: CGFloat = 16
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(padding)
        .background(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Strata.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Strata.line, lineWidth: 1)
        )
        .shadow(
            color: colorScheme == .light ? Color(red: 0.06, green: 0.09, blue: 0.16).opacity(0.04) : .clear,
            radius: 6, y: 2
        )
    }
}

struct InfoCard<Content: View>: View {
    let title: String
    var systemImage: String? = nil
    var trailing: String? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        StrataCard {
            HStack(alignment: .firstTextBaseline) {
                if let systemImage {
                    Label(title, systemImage: systemImage)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Strata.text)
                } else {
                    Text(title)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(Strata.text)
                }
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Strata.muted)
                }
            }
            content()
        }
    }
}

struct StrataInputField: View {
    let placeholder: String
    @Binding var text: String
    var monospaced: Bool = false

    var body: some View {
        TextField(placeholder, text: $text)
            .textFieldStyle(.plain)
            .font(monospaced ? .system(size: 12.5, design: .monospaced) : .system(size: 13))
            .foregroundStyle(Strata.text)
            .padding(.horizontal, 11)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Strata.bg)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Strata.line, lineWidth: 1)
            )
    }
}

struct MetricCard: View {
    let title: String
    var systemImage: String? = nil
    let value: String
    var unit: String = ""
    let subtitle: String
    var spark: [Double?] = []
    var color: Color = Strata.accent
    var fill = false
    var minValue: Double? = nil
    var maxValue: Double? = nil
    var waitingLabel: String = "—"

    var body: some View {
        StrataCard(padding: 15, radius: 14) {
            HStack(spacing: 6) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Strata.muted)
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Strata.muted)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .foregroundStyle(Strata.text)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Strata.muted)
                }
            }
            Text(subtitle)
                .font(.system(size: 11.5))
                .foregroundStyle(Strata.muted)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            if spark.compactMap({ $0 }).count > 1 {
                Sparkline(values: spark, color: color, fill: fill, minValue: minValue, maxValue: maxValue)
                    .frame(height: 34)
            } else {
                Text(waitingLabel)
                    .font(.system(size: 11))
                    .foregroundStyle(Strata.faint)
                    .frame(height: 34, alignment: .leading)
            }
        }
    }
}

struct Sparkline: View {
    let values: [Double?]
    var color: Color = Strata.accent
    var fill = false
    var minValue: Double? = nil
    var maxValue: Double? = nil

    var body: some View {
        let samples = values.compactMap { $0 }
        let low = minValue ?? samples.min() ?? 0
        let high = max(maxValue ?? samples.max() ?? 1, low + 0.001)
        Chart(values.indices, id: \.self) { i in
            if let value = values[i] {
                if fill {
                    AreaMark(
                        x: .value("Sample", i),
                        yStart: .value("Base", low),
                        yEnd: .value("Value", value)
                    )
                    .foregroundStyle(.linearGradient(colors: [color.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
                }
                LineMark(x: .value("Sample", i), y: .value("Value", value))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.7, lineJoin: .round))
            }
        }
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .clipped()
        .padding(.vertical, 2)
    }
}

struct ContextRing: View {
    let fraction: Double
    var size: CGFloat = 20
    var lineWidth: CGFloat = 2.6

    var body: some View {
        ZStack {
            Circle()
                .stroke(Strata.line, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }

    private var ringColor: Color {
        if fraction >= 0.9 { return Strata.bad }
        if fraction >= 0.75 { return Strata.warn }
        return Strata.accent
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var selectable = false
    var copyValue: String? = nil
    var onCopy: ((String) -> Void)? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.system(size: 13))
                .foregroundStyle(Strata.muted)
            Spacer(minLength: 12)
            Text(value)
                .font(selectable ? .system(size: 12.5, design: .monospaced) : .system(size: 13, weight: .medium))
                .foregroundStyle(Strata.text)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
            if let copyValue {
                Button {
                    if let onCopy {
                        onCopy(copyValue)
                    } else {
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.setString(copyValue, forType: .string)
                    }
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Strata.muted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }
}

struct ToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Strata.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(Strata.card, in: Capsule())
            .overlay(Capsule().strokeBorder(Strata.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 3)
            .padding(.bottom, 84)
            .allowsHitTesting(false)
    }
}

struct TimeLabel: View {
    let timestamp: Double?

    var body: some View {
        if let timestamp {
            Text(Self.format(timestamp))
        }
    }

    static func format(_ ts: Double) -> String {
        let d = Date(timeIntervalSince1970: ts)
        let now = Date()
        let f = DateFormatter()
        if Calendar.current.isDate(d, inSameDayAs: now) {
            f.timeStyle = .short
            f.dateStyle = .none
        } else {
            f.timeStyle = .none
            f.dateStyle = .short
        }
        return f.string(from: d)
    }
}

// MARK: - Lightweight native Markdown rendering

struct MarkdownText: View {
    let source: String

    private enum Block {
        case paragraph(String)
        case heading(String, Int)
        case bullet([String])
        case code(String)
        case quote(String)
    }

    var body: some View {
        let blocks = Self.parse(source)
        VStack(alignment: .leading, spacing: 9) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text):
                    Text(Self.inline(text))
                        .font(.system(size: 14))
                        .foregroundStyle(Strata.text)
                        .lineSpacing(3.5)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let text, let level):
                    Text(Self.inline(text))
                        .font(level <= 1 ? .system(size: 17, weight: .bold) : level == 2 ? .system(size: 15.5, weight: .bold) : .system(size: 14.5, weight: .semibold))
                        .foregroundStyle(Strata.text)
                        .textSelection(.enabled)
                case .bullet(let items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                    .foregroundStyle(Strata.muted)
                                Text(Self.inline(item))
                                    .font(.system(size: 14))
                                    .foregroundStyle(Strata.text)
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(code)
                            .font(.system(size: 12.5, design: .monospaced))
                            .foregroundStyle(Strata.text)
                            .textSelection(.enabled)
                            .padding(11)
                    }
                    .background(Strata.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Strata.line, lineWidth: 1))
                case .quote(let text):
                    Text(Self.inline(text))
                        .font(.system(size: 13.5))
                        .foregroundStyle(Strata.muted)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Strata.accent.opacity(0.6)).frame(width: 3)
                        }
                        .textSelection(.enabled)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private static func inline(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .inlineOnlyPreservingWhitespace,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }

    private static func parse(_ source: String) -> [Block] {
        let lines = source.components(separatedBy: .newlines)
        var blocks: [Block] = []
        var i = 0
        var paragraph: [String] = []
        var bullets: [String] = []

        func flushParagraph() {
            if !paragraph.isEmpty {
                blocks.append(.paragraph(paragraph.joined(separator: "\n")))
                paragraph = []
            }
        }
        func flushBullets() {
            if !bullets.isEmpty {
                blocks.append(.bullet(bullets))
                bullets = []
            }
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                flushParagraph()
                flushBullets()
                var code: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i])
                    i += 1
                }
                blocks.append(.code(code.joined(separator: "\n")))
                i += 1
                continue
            }
            if trimmed.isEmpty {
                flushParagraph()
                flushBullets()
                i += 1
                continue
            }
            if trimmed.hasPrefix("#") {
                var level = 0
                for ch in trimmed {
                    if ch == "#" { level += 1 } else { break }
                }
                if level > 0, level <= 6, trimmed.dropFirst(level).hasPrefix(" ") {
                    flushParagraph()
                    flushBullets()
                    blocks.append(.heading(String(trimmed.dropFirst(level + 1)), level))
                    i += 1
                    continue
                }
            }
            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
                flushParagraph()
                bullets.append(String(trimmed.dropFirst(2)))
                i += 1
                continue
            }
            if trimmed.hasPrefix("> ") {
                flushParagraph()
                flushBullets()
                blocks.append(.quote(String(trimmed.dropFirst(2))))
                i += 1
                continue
            }
            if trimmed == "---" || trimmed == "***" {
                flushParagraph()
                flushBullets()
                i += 1
                continue
            }
            flushBullets()
            paragraph.append(trimmed)
            i += 1
        }
        flushParagraph()
        flushBullets()
        if blocks.isEmpty && !source.isEmpty {
            blocks.append(.paragraph(source))
        }
        return blocks
    }
}
