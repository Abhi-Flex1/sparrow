import SwiftUI
import AppKit
import Charts

extension RunPhase {
    var color: Color {
        switch self {
        case .unloaded, .offline: return .secondary
        case .loading, .unloading: return .orange
        case .error: return .red
        case .idle: return .green
        case .queued: return .yellow
        case .reading: return .blue
        case .generating: return .accentColor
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

struct PhaseBadge: View {
    let phase: RunPhase
    var label: String?

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(phase.color)
                .frame(width: 7, height: 7)
            Text(label ?? phase.title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(phase.color.opacity(0.12), in: Capsule())
        .overlay(Capsule().strokeBorder(phase.color.opacity(0.25), lineWidth: 0.5))
    }
}

struct InfoCard<Content: View>: View {
    let title: String
    let systemImage: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(.primary)
                .labelStyle(.titleAndIcon)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 16))
    }
}

struct MetricCard: View {
    let title: String
    let systemImage: String
    let value: String
    var unit: String = ""
    let subtitle: String
    var spark: [Double?] = []
    var color: Color = .accentColor
    var fill = false
    var minValue: Double? = nil
    var maxValue: Double? = nil

    var body: some View {
        InfoCard(title: title, systemImage: systemImage) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(.title, design: .rounded, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                if !unit.isEmpty {
                    Text(unit)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .fixedSize(horizontal: false, vertical: true)
            if spark.compactMap({ $0 }).count > 1 {
                Sparkline(values: spark, color: color, fill: fill, minValue: minValue, maxValue: maxValue)
                    .frame(height: 36)
            } else {
                Text("Waiting for data").font(.caption).foregroundStyle(.secondary).frame(height: 36)
            }
        }
    }
}

struct Sparkline: View {
    let values: [Double?]
    var color: Color = .accentColor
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
                    AreaMark(x: .value("Sample", i), y: .value("Value", value))
                        .foregroundStyle(.linearGradient(colors: [color.opacity(0.22), .clear], startPoint: .top, endPoint: .bottom))
                }
                LineMark(x: .value("Sample", i), y: .value("Value", value))
                    .foregroundStyle(color)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .chartYScale(domain: low...high)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .padding(.vertical, 2)
    }
}

struct ContextRing: View {
    let fraction: Double
    var size: CGFloat = 22
    var lineWidth: CGFloat = 3

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(ringColor, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }

    private var ringColor: Color {
        if fraction >= 0.9 { return .red }
        if fraction >= 0.75 { return .orange }
        return .accentColor
    }
}

struct StatRow: View {
    let label: String
    let value: String
    var selectable = false
    var copyValue: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            if selectable {
                Text(value)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .multilineTextAlignment(.trailing)
            } else {
                Text(value)
                    .font(.callout)
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
            }
            if let copyValue {
                Button {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.setString(copyValue, forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Copy")
            }
        }
        .padding(.vertical, 2)
    }
}

struct ToastView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(.callout.weight(.medium))
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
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
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .paragraph(let text):
                    Text(Self.inline(text))
                        .font(.system(size: 14))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                case .heading(let text, let level):
                    Text(Self.inline(text))
                        .font(level <= 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                        .textSelection(.enabled)
                case .bullet(let items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Text("•")
                                    .foregroundStyle(.secondary)
                                Text(Self.inline(item))
                                    .font(.system(size: 14))
                                    .lineSpacing(3)
                                    .textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                case .code(let code):
                    ScrollView(.horizontal, showsIndicators: true) {
                        Text(code)
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
                case .quote(let text):
                    Text(Self.inline(text))
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .padding(.leading, 10)
                        .overlay(alignment: .leading) {
                            Rectangle().fill(Color.accentColor.opacity(0.5)).frame(width: 3)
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
