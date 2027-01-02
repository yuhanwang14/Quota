import AppKit
import QuotaCore
import SwiftUI

struct DetailDiagnosticsView: View {
    let store: AppStore

    @State private var requestedRetries: Set<RefreshSourceKey> = []
    @State private var copiedRecently = false
    @State private var copyFeedbackTask: Task<Void, Never>?
    @Environment(\.locale) private var locale

    var body: some View {
        DetailPageScaffold(
            title: QuotaL10n.resource("sidebar.diagnostics")
        ) {
            HStack(spacing: 8) {
                Button {
                    Task {
                        await store.refreshDiagnostics(force: true)
                    }
                } label: {
                    Text("detail.diagnostics.recheck", tableName: "Detail", bundle: .module)
                }
                .controlSize(.small)
                .disabled(store.isLoadingDiagnostics)

                Button {
                    copySanitizedDiagnostics()
                } label: {
                    Label {
                        Text(copiedRecently ? "detail.diagnostics.copied" : "detail.diagnostics.copy", tableName: "Detail", bundle: .module)
                    } icon: {
                        Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                    }
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
            }
        } content: {
            if let diag = store.diagnosticsSnapshot {
                let issues = diag.sources.filter { $0.isError || $0.isStale }
                if !issues.isEmpty {
                    issuesSection(issues.filter(\.isError) + issues.filter { !$0.isError })
                }
                let otherSources = diag.sources.filter { !$0.isError && !$0.isStale }
                if !otherSources.isEmpty {
                    sourcesSection(otherSources)
                }
                toolsSection(diag: diag)
                exchangeRateSection
                coverageAndTruncationSection
                localFilesSection(diag.localFiles)
            } else {
                DetailCard(reduceTransparency: store.reduceTransparency) {
                    HStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("detail.diagnostics.collecting", tableName: "Detail", bundle: .module)
                            .font(.system(size: 13))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onAppear {
            if store.diagnosticsSnapshot == nil {
                Task {
                    await store.refreshDiagnostics()
                }
            }
        }
        .onDisappear {
            copyFeedbackTask?.cancel()
            copyFeedbackTask = nil
        }
    }

    private func toolsSection(diag: DiagnosticsSnapshot) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.tools.title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 14, weight: .semibold))

                toolRow(name: "OpenCodex (ocx)", info: diag.ocxTool)
                HairlineDivider()
                toolRow(name: "agy", info: diag.agyTool)
                HairlineDivider()
                toolRow(name: "zstd", info: diag.zstdTool)
            }
        }
    }

    private func toolRow(name: String, info: ToolDiscoveryInfo) -> some View {
        let sourceKind: DataSourceKind = switch info.tool {
        case .ocx: .ocx
        case .agy: .agy
        case .zstd: .codex
        }
        let isDisabled = !store.isSourceEnabled(sourceKind)
        let pathText = isDisabled
            ? QuotaL10n.string("common.off", locale: locale)
            : (info.resolvedPath.map { DiagnosticsFormatter.sanitizedPathDisplay($0, locale: locale) }
                ?? QuotaL10n.string("common.not_detected", locale: locale))
        let methodText = isDisabled
            ? QuotaL10n.string("common.off", locale: locale)
            : info.method.displayTitle(locale: locale)

        return HStack(spacing: 12) {
            Text(verbatim: name)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .frame(width: 44, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: pathText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(info.resolvedPath == nil || isDisabled ? .secondary : .primary)
                    .textSelection(.enabled)
                Text(verbatim: QuotaL10n.format("detail.diagnostics.tools.method", table: "Detail", locale: locale, methodText))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button {
                let draft: String
                switch info.tool {
                case .ocx:
                    draft = store.preferences.customOcxPath ?? ""
                case .agy:
                    draft = store.preferences.customAgyPath ?? ""
                case .zstd:
                    draft = ""
                }
                store.redetectTool(info.tool, draftPath: draft)
            } label: {
                Text("settings.paths.redetect", bundle: .module)
            }
            .controlSize(.small)
            .disabled(isDisabled)
        }
    }

    @ViewBuilder
    private var exchangeRateSection: some View {
        let references = store.snapshot.exchangeRateReferences
        if !references.isEmpty {
            let dates = references.compactMap { reference -> String? in
                guard case let .published(date) = reference else { return nil }
                return TimestampNormalizer.utcDayString(from: date)
            }.sorted()
            DetailCard(reduceTransparency: store.reduceTransparency) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("detail.diagnostics.fx.title", tableName: "Detail", bundle: .module)
                        .font(.system(size: 14, weight: .semibold))
                    if !dates.isEmpty {
                        Text(verbatim: QuotaL10n.format(
                            "detail.diagnostics.fx.date", table: "Detail", locale: locale, dates.joined(separator: ", ")
                        ))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    }
                    if references.contains(.unavailable) {
                        Text("detail.diagnostics.fx.unavailable", tableName: "Detail", bundle: .module)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var coverageAndTruncationSection: some View {
        let today = store.snapshot.ocxUsageToday.value
        let all = store.snapshot.ocxUsageAll.value

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.coverage.title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 14, weight: .semibold))

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 276), spacing: 12, alignment: .topLeading)]) {
                    coverageBox(titleKey: "detail.diagnostics.coverage.today", report: today)
                    coverageBox(titleKey: "detail.diagnostics.coverage.all", report: all)
                }
            }
        }
    }

    @ViewBuilder
    private func coverageBox(titleKey: String, report: UsageReport?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: QuotaL10n.string(titleKey, table: "Detail", locale: locale))
                .font(.system(size: 12, weight: .medium))

            if let report {
                let s = report.summary
                let t = report.truncation
                HStack(spacing: 4) {
                    if report.hasLowCoverage {
                        Image(systemName: "circle.dotted")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: QuotaL10n.format(
                        "detail.diagnostics.coverage.summary",
                        table: "Detail",
                        locale: locale,
                        MetricFormatters.formatPercent(s.coverageRatio),
                        MetricFormatters.formatTokensExact(Int64(s.measuredRequests)),
                        MetricFormatters.formatTokensExact(Int64(s.requests)),
                        MetricFormatters.formatTokensExact(Int64(s.unreportedRequests))
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                HStack(spacing: 4) {
                    if report.mayBeTruncated {
                        Image(systemName: "exclamationmark.circle")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: QuotaL10n.format(
                        "detail.diagnostics.coverage.flags",
                        table: "Detail",
                        locale: locale,
                        Int64(report.days.count),
                        flagText(t.historyTruncated),
                        flagText(t.entriesTruncated),
                        Int64(t.entriesDropped),
                        flagText(t.usageIncomplete)
                    ))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let reason = t.usageIncompleteReason, !reason.isEmpty {
                    Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(reason, locale: locale))
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text("detail.diagnostics.not_loaded", tableName: "Detail", bundle: .module)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }

    private func issuesSection(_ issues: [SourceDiagnosticEntry]) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.issues", tableName: "Detail", bundle: .module)
                    .font(.headline)
                ForEach(issues) { entry in
                    if entry.id != issues.first?.id {
                        HairlineDivider()
                    }
                    issueRow(entry)
                }
            }
        }
    }

    private func issueRow(_ entry: SourceDiagnosticEntry) -> some View {
        let name = DiagnosticsFormatter.sanitizedTextDisplay(entry.localizedLabel(locale: locale), locale: locale)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: entry.isError ? "exclamationmark.triangle.fill" : "clock")
                .foregroundStyle(entry.isError ? Color.orange : Color.secondary)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: name)
                    .fontWeight(.semibold)
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    VStack(alignment: .leading, spacing: 4) {
                        let message = entry.localizedStatusText(now: context.date, locale: locale)
                        Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(message, locale: locale))
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        if let detail = entry.errorDetail, !detail.isEmpty {
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(detail, locale: locale))
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                                .foregroundStyle(.secondary)
                        }
                        HStack(spacing: 12) {
                            if let fetchedAt = entry.fetchedAt {
                                if !entry.isStale {
                                    let age = MetricFormatters.formatRelativeAge(since: fetchedAt, now: context.date, locale: locale)
                                    Text(verbatim: QuotaL10n.format("detail.diagnostics.last_success", table: "Detail", locale: locale, age))
                                }
                                Text(verbatim: DetailFormatting.formatLocalDateTime(fetchedAt, locale: locale))
                            }
                            if let duration = entry.lastDurationMs {
                                Text(verbatim: "\(duration) ms")
                            }
                        }
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    }
                }
            }

            Spacer(minLength: 0)
            if let kind = entry.labelKind {
                let retry = DiagnosticRetry(kind, snapshot: store.snapshot)
                Button {
                    requestedRetries.insert(retry.key)
                    store.retrySource(retry.key)
                } label: {
                    Text("common.retry", bundle: .module)
                }
                .controlSize(.small)
                .accessibilityLabel(Text(verbatim: QuotaL10n.format("detail.diagnostics.retry_source", table: "Detail", locale: locale, name)))
                .disabled(retry.isRefreshing || !store.isSourceEnabled(retry.key.sourceKind))
                .onChange(of: retry) { _, new in
                    guard !new.isRefreshing, requestedRetries.remove(new.key) != nil else { return }
                    Task { await store.refreshDiagnostics(force: true) }
                }
            }
        }
    }

    private func sourcesSection(_ sources: [SourceDiagnosticEntry]) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.sources.title", tableName: "Detail", bundle: .module)
                    .font(.headline)
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                    GridRow {
                        Text("detail.diagnostics.sources.col.source", tableName: "Detail", bundle: .module)
                        Text("detail.diagnostics.sources.col.status", tableName: "Detail", bundle: .module)
                        Text("detail.diagnostics.sources.col.duration", tableName: "Detail", bundle: .module)
                        Text("detail.diagnostics.sources.col.last_updated", tableName: "Detail", bundle: .module)
                    }
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    HairlineDivider()
                        .gridCellUnsizedAxes(.horizontal)
                    ForEach(sources) { entry in
                        GridRow {
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(entry.localizedLabel(locale: locale), locale: locale))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(entry.localizedStatusText(locale: locale), locale: locale))
                                .foregroundStyle(.secondary)
                            Text(verbatim: entry.lastDurationMs.map { "\($0) ms" } ?? "—")
                                .gridColumnAlignment(.trailing)
                                .monospacedDigit()
                            Text(verbatim: entry.fetchedAt.map { DetailFormatting.formatLocalDateTime($0, locale: locale) } ?? "—")
                                .gridColumnAlignment(.trailing)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func localFilesSection(_ files: [LocalFileDiagnosticItem]) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.files.title", tableName: "Detail", bundle: .module)
                    .font(.headline)
                ForEach(files) { file in
                    if file.id != files.first?.id {
                        HairlineDivider()
                    }
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(file.localizedLabel(locale: locale), locale: locale))
                                .fontWeight(.medium)
                            if !file.displayPath.isEmpty {
                                Text(verbatim: DiagnosticsFormatter.sanitizedPathDisplay(file.displayPath, locale: locale))
                                    .monospaced()
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            if let note = file.localizedNote(locale: locale) {
                                Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(note, locale: locale))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(verbatim: file.exists ? DiagnosticsFormatter.formatByteSize(file.byteSize) : file.missingStatusText(locale: locale))
                                .foregroundStyle(file.isMissingError ? Color.orange : (file.exists ? Color.primary : Color.secondary))
                            if let modifiedAt = file.modifiedAt {
                                Text(verbatim: DetailFormatting.formatLocalDateTime(modifiedAt, locale: locale))
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel(Text("detail.diagnostics.files.col.modified", tableName: "Detail", bundle: .module))
                                    .accessibilityValue(Text(verbatim: DetailFormatting.formatLocalDateTime(modifiedAt, locale: locale)))
                            }
                        }
                        .monospacedDigit()
                        .fixedSize()
                    }
                    .font(.callout)
                }
            }
        }
    }

    private func flagText(_ value: Bool) -> String {
        QuotaL10n.string(value ? "detail.diagnostics.flag.yes" : "detail.diagnostics.flag.no", table: "Detail", locale: locale)
    }

    private func copySanitizedDiagnostics() {
        Task {
            let summary = await store.buildSanitizedDiagnosticSummary()
            let finalSummary = QuotaL10n.localizeSanitized(DiagnosticsFormatter.finalizeForClipboard(summary), locale: locale)
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(finalSummary, forType: .string)

            copiedRecently = true
            copyFeedbackTask?.cancel()
            copyFeedbackTask = Task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                copiedRecently = false
            }
        }
    }
}

private extension SourceDiagnosticEntry {
    var errorDetail: String? {
        switch statusKind {
        case .error(let error), .errorCached(let error), .partialRead(let error):
            switch error {
            case .nonZeroExit(_, let summary), .decodeFailed(let summary),
                 .databaseOpenFailed(let summary), .partialRead(_, _, let summary):
                return TextSanitizer.sanitizeField(summary)
            default:
                return nil
            }
        default:
            return nil
        }
    }
}

private struct DiagnosticRetry: Equatable {
    let key: RefreshSourceKey
    let isRefreshing: Bool
    let stamp: SourceVersionStamp
    let error: SourceError?

    init(_ kind: SourceDiagnosticKind, snapshot: CoordinatorSnapshot) {
        switch kind {
        case .ocxQuota: self.init(.ocxAccounts, snapshot.ocxAccounts)
        case .agyQuota: self.init(.agyAccounts, snapshot.agyAccounts)
        case .ocxToday: self.init(.ocxUsage(.today, .all), snapshot.ocxUsageToday)
        case .ocxSevenDays: self.init(.ocxUsage(.sevenDays, .all), snapshot.ocxUsage7d)
        case .ocxThirtyDays: self.init(.ocxUsage(.thirtyDays, .all), snapshot.ocxUsage30d)
        case .ocxAll: self.init(.ocxUsage(.all, .all), snapshot.ocxUsageAll)
        case .codexLegacy: self.init(.codexHistory, snapshot.codexHistory)
        case .codexRollout: self.init(.codexTokenHistory, snapshot.codexTokenHistory)
        case .claudeHistory: self.init(.claudeHistory, snapshot.claudeHistory)
        case .agyHistory: self.init(.agyHistory, snapshot.agyHistory)
        case .agyTokenScan: self.init(.agyTokenHistory, snapshot.agyTokenHistory)
        case .cursorHistory: self.init(.cursorHistory, snapshot.cursorHistory)
        }
    }

    private init<Value>(_ key: RefreshSourceKey, _ state: SourceFetchState<Value>) {
        self.key = key
        isRefreshing = state.isRefreshing
        stamp = state.versionStamp
        error = state.lastError
    }
}
