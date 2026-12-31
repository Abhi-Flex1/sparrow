import SwiftUI
import AppKit

struct RunStats {
    let decode: Double?
    let prefill: Double?
    let dmin: Double?
    let dmax: Double?
    let pmin: Double?
    let pmax: Double?
    let count: Int
    let avgIn: Double
    let avgOut: Double
    let reused: Double
    let dTok: Double
    let pTok: Double
}

struct MonitorView: View {
    @EnvironmentObject private var model: SparrowModel
    @State private var page = "Overview"
    @State private var logsExpanded = true
    @State private var onlyErrors = false

    private var state: PanelState? { model.state }
    private var requests: [RequestRecord] { state?.requests ?? [] }
    private var history: [HistoryPoint] { state?.history ?? [] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if page == "Overview" {
                    statusCard
                    metricsGrid
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 390), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        contextCard
                        barsCard
                    }
                    sessionCard
                } else if page == "Requests" {
                    requestsCard
                    attemptsCard
                } else {
                    logsCard
                }
            }
            .frame(maxWidth: 980)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity)
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Picker("Monitor", selection: $page) {
                    ForEach(["Overview", "Requests", "Logs"], id: \.self) { Text($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
            }
        }
        .task(id: page) {
            while page == "Logs" && !Task.isCancelled {
                await model.refreshLogs()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    // MARK: - Status

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                Text(model.shortModelName).font(.title3.weight(.semibold))
                    .lineLimit(1).truncationMode(.middle)
                Spacer()
                if let last = requests.first, let tps = last.decodeTps, tps > 0 {
                    Text("Last response: \(Fmt.number(last.output ?? 0)) tokens · \(String(format: "%.1f", tps)) tok/s")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            if model.phase != .idle {
                Text(model.statusSummary)
                    .font(.callout)
                    .foregroundStyle(model.phase == .error ? .red : .secondary)
                    .textSelection(.enabled)
            }
            if model.phase == .loading || model.phase == .reading || model.phase == .unloading {
                ProgressView()
                    .progressViewStyle(.linear)
            }
        }
    }

    // MARK: - Metrics

    private var stats: RunStats {
        let done = requests.filter { ($0.decodeTps ?? 0) > 0 && ($0.output ?? 0) > 0 }
        let dTok = done.reduce(0.0) { $0 + ($1.output ?? 0) }
        let dSec = done.reduce(0.0) { $0 + (($1.output ?? 0) / max(($1.decodeTps ?? 1), 0.001)) }
        let long = done.filter { (($0.input ?? 0) - ($0.cached ?? 0)) >= 1000 && ($0.ttftS ?? 0) > 0 }
        let pTok = long.reduce(0.0) { $0 + (($1.input ?? 0) - ($1.cached ?? 0)) }
        let pSec = long.reduce(0.0) { $0 + ($1.ttftS ?? 0) }
        let dList = done.compactMap { $0.decodeTps }
        let pList = long.compactMap { $0.prefillTps }
        let allIn = requests.reduce(0.0) { $0 + ($1.input ?? 0) }
        let allCached = requests.reduce(0.0) { $0 + ($1.cached ?? 0) }
        return RunStats(
            decode: dSec > 0 ? dTok / dSec : nil,
            prefill: pSec > 0 ? pTok / pSec : nil,
            dmin: dList.min(),
            dmax: dList.max(),
            pmin: pList.min(),
            pmax: pList.max(),
            count: requests.count,
            avgIn: requests.isEmpty ? 0 : allIn / Double(requests.count),
            avgOut: done.isEmpty ? 0 : dTok / Double(done.count),
            reused: allIn > 0 ? allCached / allIn : 0,
            dTok: dTok,
            pTok: pTok
        )
    }

    private var metricsGrid: some View {
        let s = stats
        let st = state?.status
        let host = state?.host
        let sys = state?.sys
        let e = state?.engine

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 242), spacing: 12, alignment: .top)], spacing: 12) {
            MetricCard(
                title: "Generation",
                systemImage: "gauge",
                value: s.decode.map { String(format: "%.1f", $0) } ?? "—",
                unit: "tok/s",
                subtitle: "Average prefill: \(s.prefill.map { String(format: "%.0f", $0) } ?? "—") tok/s",
                spark: requests.reversed().map { $0.decodeTps },
                color: .accentColor,
                minValue: 0
            )
            MetricCard(
                title: "GPU",
                systemImage: "display",
                value: sys?.gpuUtil.map { String(format: "%.0f", $0) } ?? "—",
                unit: "%",
                subtitle: "\(sys?.chip ?? "Apple Silicon") · \(sys?.gpuCores.map { "\($0) GPU cores" } ?? "GPU")",
                spark: history.map { $0.gpu },
                color: .accentColor,
                minValue: 0,
                maxValue: 100
            )
            MetricCard(
                title: "Memory",
                systemImage: "memorychip",
                value: st?.currentMib.map { String(format: "%.2f", $0 / 1024) } ?? "—",
                unit: st?.limitMib.map { String(format: "/ %.1f GB", $0 / 1024) } ?? e?.budget ?? "",
                subtitle: {
                    if let slots = st?.slots, slots > 0 {
                        return "\(Fmt.number(slots)) resident experts"
                    }
                    return "RAM budget"
                }(),
                spark: history.map { $0.current },
                color: .accentColor,
                fill: true,
                minValue: 0
            )
            MetricCard(
                title: "Expert Cache",
                systemImage: "target",
                value: st?.decodeHit.map { String(format: "%.1f", $0 * 100) } ?? "—",
                unit: "%",
                subtitle: "Hit rate during generation",
                spark: history.map { $0.decodeHit.map { $0 * 100 } },
                color: .accentColor
            )
            MetricCard(
                title: "Thermal State",
                systemImage: "thermometer.medium",
                value: Fmt.thermal(st?.thermal),
                subtitle: "macOS thermal pressure",
                spark: history.map { point in
                    switch point.thermal {
                    case "nominal": return 0.0
                    case "fair": return 1.0
                    case "serious": return 2.0
                    case "critical": return 3.0
                    default: return nil
                    }
                },
                color: .orange,
                minValue: 0,
                maxValue: 3
            )
            MetricCard(
                title: "Memory Pressure",
                systemImage: "bolt.fill",
                value: Fmt.pressure(host?.pressure),
                subtitle: String(format: "Swap %.1f / %.1f GB", (host?.swapUsedMib ?? 0) / 1024, (host?.swapTotalMib ?? 0) / 1024),
                spark: history.map { $0.swap },
                color: .orange
            )
            MetricCard(
                title: "SSD Throughput",
                systemImage: "internaldrive",
                value: sys?.diskReadMbs.map { String(format: $0 < 10 ? "%.1f" : "%.0f", $0) } ?? "—",
                unit: "MB/s",
                subtitle: String(format: "System write %.1f MB/s", sys?.diskWriteMbs ?? 0),
                spark: history.map { $0.diskRead },
                color: .blue,
                minValue: 0
            )
            MetricCard(
                title: "Expert SSD Read",
                systemImage: "internaldrive",
                value: latestReadRate.map { String(format: "%.0f", $0) } ?? "—",
                unit: "MB/s",
                subtitle: st?.readBytes.map { String(format: "%.1f GB total", $0 / 1_000_000_000) } ?? "Streamed experts from SSD",
                spark: readRateSeries,
                color: .blue,
                minValue: 0
            )
            MetricCard(
                title: "CPU",
                systemImage: "cpu",
                value: sys?.cpuUtil.map { String(format: "%.0f", $0) } ?? "—",
                unit: "%",
                subtitle: "\(sys?.cpuCores.map { "\($0) cores" } ?? "CPU") · \(sys?.chip ?? "")",
                spark: history.map { $0.cpu },
                color: .accentColor,
                minValue: 0,
                maxValue: 100
            )
        }
    }

    private var readRateSeries: [Double?] {
        guard history.count > 1 else { return [] }
        var result: [Double?] = [nil]
        for i in 1..<history.count {
            let prev = history[i - 1]
            let cur = history[i]
            if let a = prev.readBytes, let b = cur.readBytes, b >= a, let t0 = prev.t, let t1 = cur.t, t1 > t0 {
                result.append((b - a) / 1_000_000 / (t1 - t0))
            } else {
                result.append(nil)
            }
        }
        return result
    }

    private var latestReadRate: Double? {
        readRateSeries.last ?? nil
    }

    // MARK: - Context & bars

    private var contextValues: (active: Double, maxCtx: Double, cached: Double, free: Double) {
        let st = state?.status
        let maxCtx = st?.contextTokens ?? 0
        let block = st?.kvBlockTokens ?? 32
        let active = (st?.kvPagesActive ?? 0) * block
        let cached = (st?.kvPagesCache ?? 0) * block
        let free = max(0, maxCtx - active)
        return (active, maxCtx, cached, free)
    }

    private var contextCard: some View {
        let v = contextValues
        return InfoCard(title: "Context & Memory", systemImage: "gauge") {
            HStack(alignment: .center, spacing: 20) {
                ContextDonut(active: v.active, limit: v.maxCtx)
                    .frame(width: 136, height: 136)
                VStack(alignment: .leading, spacing: 7) {
                    legendRow(color: Color(nsColor: .tertiaryLabelColor), label: "Cached", value: v.maxCtx > 0 ? Fmt.tokens(v.cached) : "—")
                    legendRow(color: .accentColor, label: "Active", value: v.maxCtx > 0 ? Fmt.tokens(v.active) : "—")
                    legendRow(color: Color(nsColor: .separatorColor), label: "Free", value: v.maxCtx > 0 ? Fmt.tokens(v.free) : "—")
                    if let ready = state?.engine?.readyAt {
                        Divider().padding(.vertical, 2)
                        Text("Ready since \(TimeLabel.format(ready))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func legendRow(color: Color, label: String, value: String) -> some View {
        HStack(spacing: 7) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer(minLength: 10)
            Text(value)
                .font(.callout.monospacedDigit())
        }
        .frame(minWidth: 138)
    }

    private var barsCard: some View {
        let st = state?.status
        let host = state?.host
        let totalMib = host?.totalMib ?? 0
        let reclaimable = host?.reclaimableMib ?? 0
        let used = max(0, totalMib - reclaimable)
        let experts = st?.experts ?? 0
        let slots = st?.slots ?? 0
        return InfoCard(title: "Memory & Expert Residency", systemImage: "memorychip") {
            VStack(alignment: .leading, spacing: 12) {
                ProgressRow(
                    title: "Resident experts",
                    detail: experts > 0 ? String(format: "%@ / %@ · %.1f GB", Fmt.number(slots), Fmt.number(experts), slots * (st?.slotBytes ?? 0) / 1_073_741_824) : "—",
                    fraction: experts > 0 ? slots / experts : 0,
                    tint: .accentColor
                )
                ProgressRow(
                    title: "System memory used",
                    detail: totalMib > 0 ? String(format: "%.1f / %.1f GB", used / 1024, totalMib / 1024) : "—",
                    fraction: totalMib > 0 ? used / totalMib : 0,
                    tint: .accentColor
                )
                ProgressRow(
                    title: "Reclaimable memory",
                    detail: totalMib > 0 ? String(format: "%.1f GB (macOS reserve %@ MiB)", reclaimable / 1024, Fmt.number(host?.reserveMib ?? 0)) : "—",
                    fraction: totalMib > 0 ? reclaimable / totalMib : 0,
                    tint: reclaimable < (host?.reserveMib ?? 0) * 1.3 ? .orange : .accentColor
                )
                if let st, let hit = st.decodeHit {
                    ProgressRow(
                        title: "Decode expert cache hit rate",
                        detail: String(format: "%.1f%%", hit * 100),
                        fraction: hit,
                        tint: .accentColor
                    )
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Session cache

    private var sessionCard: some View {
        let st = state?.status
        let reused = requests.filter { ($0.cached ?? 0) > 0 }.count
        let stateBytes = ((st?.stateBytes ?? 0) + (st?.stateDiskBytes ?? 0)) / 1_048_576
        let lastReq = requests.first
        let reusePct: String = {
            guard let prompt = st?.cachePromptTokens, prompt > 0, let cached = st?.cacheReusedTokens else { return "—" }
            return String(format: "%@ tok (%.0f%%)", Fmt.number(cached), cached / prompt * 100)
        }()
        let draftAcceptance: String = {
            guard let acc = st?.draftAcceptance, !requests.isEmpty else { return "—" }
            return String(format: "%.1f%%", acc * 100)
        }()
        return InfoCard(title: "Prefix & Session Cache", systemImage: "square.stack.3d.up.fill") {
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 5) {
                    StatRow(label: "Prefix reuse", value: requests.isEmpty ? "—" : "\(reused) / \(requests.count) requests")
                    StatRow(label: "Cached state entries", value: st?.stateEntries.map { Fmt.number($0) } ?? "—")
                    StatRow(label: "Cached state size", value: st == nil ? "—" : String(format: "%.0f MB", stateBytes))
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 5) {
                    StatRow(label: "Last request cached", value: lastReq.map { "\(Fmt.number($0.cached ?? 0)) / \(Fmt.number($0.input ?? 0)) tok" } ?? "—")
                    StatRow(label: "Session reused tokens", value: reusePct)
                    StatRow(label: "Cache hits / evictions", value: st == nil ? "—" : "\(Fmt.number(st?.cacheHits ?? 0)) / \(Fmt.number(st?.stateEvictions ?? 0))")
                    StatRow(label: "Draft acceptance", value: draftAcceptance)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    // MARK: - Requests

    private struct RequestRow: Identifiable {
        let index: Int
        let record: RequestRecord
        var id: Int { index }
    }

    private var requestRows: [RequestRow] {
        Array(requests.prefix(50).enumerated()).map { RequestRow(index: $0.offset, record: $0.element) }
    }

    private var requestsCard: some View {
        let rows = requestRows
        let s = stats
        return InfoCard(title: "Recent Requests", systemImage: "list.number") {
            if rows.isEmpty {
                ContentUnavailableView {
                    Label("No Requests Yet", systemImage: "tray")
                } description: {
                    Text("Requests sent to the local API will appear here.")
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                Table(rows) {
                    TableColumn("Time") { row in
                        Text(row.record.time ?? "—").monospacedDigit()
                    }
                    .width(min: 64, ideal: 72)
                    TableColumn("Status") { row in
                        Text(statusLabel(row.record.status))
                            .foregroundStyle(statusColor(row.record.status))
                    }
                    .width(min: 66, ideal: 78)
                    TableColumn("Input") { row in
                        Text(Fmt.number(row.record.input ?? 0)).monospacedDigit()
                    }
                    .width(min: 50, ideal: 62)
                    TableColumn("Cached") { row in
                        Text(Fmt.number(row.record.cached ?? 0)).monospacedDigit()
                    }
                    .width(min: 50, ideal: 62)
                    TableColumn("Output") { row in
                        Text(row.record.output.map { Fmt.number($0) } ?? "—").monospacedDigit()
                    }
                    .width(min: 50, ideal: 62)
                    TableColumn("Prefill") { row in
                        Text(row.record.prefillTps.map { String(format: "%.1f", $0) } ?? "—").monospacedDigit()
                    }
                    .width(min: 50, ideal: 60)
                    TableColumn("Decode") { row in
                        Text(row.record.decodeTps.map { String(format: "%.1f", $0) } ?? "—").monospacedDigit()
                    }
                    .width(min: 50, ideal: 60)
                    TableColumn("Hit") { row in
                        Text(row.record.hit.map { String(format: "%.1f%%", $0 * 100) } ?? "—").monospacedDigit()
                    }
                    .width(min: 48, ideal: 58)
                    TableColumn("Duration") { row in
                        Text(row.record.durationS.map { String(format: "%.1f s", $0) } ?? "—").monospacedDigit()
                    }
                    .width(min: 54, ideal: 68)
                }
                .frame(height: 360)
                if let readyAt = state?.engine?.readyAt, s.count > 0 {
                    Text("\(s.count) req · \(Fmt.number(s.pTok)) in\(s.prefill.map { String(format: " (%.0f t/s)", $0) } ?? "") · \(Fmt.number(s.dTok)) out\(s.decode.map { String(format: " (%.1f t/s)", $0) } ?? "") · since \(TimeLabel.format(readyAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 4)
                }
            }
        }
    }

    private func statusLabel(_ status: String?) -> String {
        switch status {
        case "done": return "Done"
        case "cancelled": return "Cancelled"
        case "length": return "Length"
        case .some(let s): return s.capitalized
        case nil: return "—"
        }
    }

    private func statusColor(_ status: String?) -> Color {
        switch status {
        case "done": return .green
        case "cancelled": return .red
        case "length": return .orange
        default: return .secondary
        }
    }

    // MARK: - Startup attempts

    private struct AttemptRow: Identifiable {
        let index: Int
        let attempt: StartupAttempt
        var id: Int { index }
    }

    private var attemptsCard: some View {
        let attempts = state?.engine?.attempts ?? []
        let rows = Array(attempts.enumerated()).map { AttemptRow(index: $0.offset, attempt: $0.element) }
        return Group {
            if !rows.isEmpty {
                InfoCard(title: "Startup Budget Attempts", systemImage: "list.bullet.rectangle") {
                    Table(rows) {
                        TableColumn("Time") { row in Text(row.attempt.time ?? "—").monospacedDigit() }
                            .width(min: 60, ideal: 72)
                        TableColumn("Budget") { row in Text(row.attempt.budget ?? "—") }
                            .width(min: 55, ideal: 68)
                        TableColumn("Reclaimable") { row in
                            Text(row.attempt.reclaimableBefore.map { Fmt.mib($0) } ?? "—").monospacedDigit()
                        }
                        .width(min: 70, ideal: 86)
                        TableColumn("Refusals") { row in
                            Text("\(row.attempt.refusals ?? 0)").monospacedDigit()
                        }
                        .width(min: 50, ideal: 58)
                        TableColumn("At Refusal") { row in
                            Text(row.attempt.reclaimableAtRefusal.map { Fmt.mib($0) } ?? "—").monospacedDigit()
                        }
                        .width(min: 60, ideal: 76)
                        TableColumn("Result") { row in
                            Text(resultLabel(row.attempt.result))
                                .foregroundStyle(resultColor(row.attempt.result))
                        }
                        .width(min: 56, ideal: 74)
                    }
                    .frame(height: min(190, CGFloat(max(rows.count, 1)) * 26 + 34))
                }
            }
        }
    }

    private func resultLabel(_ result: String?) -> String {
        switch result {
        case "starting": return "Starting"
        case "ready": return "Ready"
        case "exited": return "Exited"
        case "refused": return "Refused"
        case "cancelled": return "Cancelled"
        case .some(let r): return r.capitalized
        case nil: return "—"
        }
    }

    private func resultColor(_ result: String?) -> Color {
        switch result {
        case "ready": return .green
        case "refused", "exited": return .red
        case "starting": return .orange
        default: return .secondary
        }
    }

    // MARK: - Logs

    private var logsCard: some View {
        InfoCard(title: "Engine Logs", systemImage: "doc.text.magnifyingglass") {
            DisclosureGroup(isExpanded: $logsExpanded) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("Errors and panel messages only", isOn: $onlyErrors)
                            .toggleStyle(.checkbox)
                        Spacer()
                        Button {
                            Task { await model.refreshLogs() }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                        }
                        .controlSize(.small)
                    }
                    let filtered = onlyErrors
                        ? model.logs.filter { $0.localizedCaseInsensitiveContains("error") || $0.hasPrefix("== panel") }
                        : model.logs
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 1) {
                            ForEach(Array(filtered.suffix(600).enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(logColor(line))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(8)
                    }
                    .frame(height: 420)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 0.5))
                }
                .padding(.top, 8)
            } label: {
                Text(logsExpanded ? "Hide log output" : "Show log output (\(model.logs.count) lines)")
                    .font(.callout)
            }
        }
    }

    private func logColor(_ line: String) -> Color {
        if line.localizedCaseInsensitiveContains("error") { return .red }
        if line.hasPrefix("== panel") { return .accentColor }
        return .primary
    }
}

// MARK: - Monitor subviews

struct ContextDonut: View {
    let active: Double
    let limit: Double

    var body: some View {
        let fraction = limit > 0 ? max(0, min(1, active / limit)) : 0
        ZStack {
            Circle()
                .stroke(Color(nsColor: .separatorColor).opacity(0.25), lineWidth: 14)
            Circle()
                .trim(from: 0, to: max(0.001, fraction))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(limit > 0 ? "\(Int((fraction * 100).rounded()))%" : "—")
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                Text(limit > 0 ? "\(Fmt.tokens(active)) / \(Fmt.tokens(limit))" : modelUnloaded)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
        .padding(10)
    }

    private var modelUnloaded: String { "Not loaded" }
}

struct ProgressRow: View {
    let title: String
    let detail: String
    let fraction: Double
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .font(.callout)
                Spacer()
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ProgressView(value: max(0, min(1, fraction)))
                .progressViewStyle(.linear)
                .tint(tint)
        }
    }
}
