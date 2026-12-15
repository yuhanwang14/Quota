import AppKit
import QuotaCore
import SwiftUI

struct DetailDiagnosticsView: View {
    let store: AppStore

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
                toolsSection(diag: diag)
                coverageAndTruncationSection
                sourcesTableSection(diag: diag)
                localFilesTableSection(diag: diag)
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

                toolRow(name: "ocx", info: diag.ocxTool)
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

    private var coverageAndTruncationSection: some View {
        let today = store.snapshot.ocxUsageToday.value
        let all = store.snapshot.ocxUsageAll.value

        return DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 10) {
                Text("detail.diagnostics.coverage.title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 14, weight: .semibold))

                HStack(spacing: 12) {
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
                .hoverCard(t.usageIncompleteReason.map { DiagnosticsFormatter.sanitizedTextDisplay($0, locale: locale) } ?? "")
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

    private func sourcesTableSection(diag: DiagnosticsSnapshot) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                Text("detail.diagnostics.sources.title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 14, weight: .semibold))

                Table(diag.sources) {
                    TableColumn(QuotaL10n.string("detail.diagnostics.sources.col.source", table: "Detail", locale: locale)) { entry in
                        Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(entry.localizedLabel(locale: locale), locale: locale))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .width(min: 125, ideal: 145)

                    TableColumn(QuotaL10n.string("detail.diagnostics.sources.col.status", table: "Detail", locale: locale)) { entry in
                        HStack(spacing: 4) {
                            if entry.isError {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.orange)
                            } else if entry.isStale {
                                Image(systemName: "clock")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(entry.localizedStatusText(locale: locale), locale: locale))
                                .font(.system(size: 12))
                                .foregroundStyle(entry.isError ? Color.orange : Color.secondary)
                        }
                    }
                    .width(min: 130, ideal: 165)

                    TableColumn(QuotaL10n.string("detail.diagnostics.sources.col.duration", table: "Detail", locale: locale)) { entry in
                        Text(verbatim: entry.lastDurationMs.map { "\($0) ms" } ?? "—")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 64, ideal: 72)

                    TableColumn(QuotaL10n.string("detail.diagnostics.sources.col.last_updated", table: "Detail", locale: locale)) { entry in
                        Text(verbatim: entry.fetchedAt.map { DetailFormatting.formatLocalDateTime($0, locale: locale) } ?? "—")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 135, ideal: 148)
                }
                .id("diag-sources-\(locale.identifier)")
                .frame(minHeight: 200, idealHeight: 230)
            }
        }
    }

    private func localFilesTableSection(diag: DiagnosticsSnapshot) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                Text("detail.diagnostics.files.title", tableName: "Detail", bundle: .module)
                    .font(.system(size: 14, weight: .semibold))

                Table(diag.localFiles) {
                    TableColumn(QuotaL10n.string("detail.diagnostics.files.col.item", table: "Detail", locale: locale)) { file in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(file.localizedLabel(locale: locale), locale: locale))
                                .font(.system(size: 12, weight: .medium))
                            if let note = file.localizedNote(locale: locale) {
                                Text(verbatim: DiagnosticsFormatter.sanitizedTextDisplay(note, locale: locale))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .width(min: 125, ideal: 145)

                    TableColumn(QuotaL10n.string("detail.diagnostics.files.col.path", table: "Detail", locale: locale)) { file in
                        let safeDisplay = DiagnosticsFormatter.sanitizedPathDisplay(file.displayPath, locale: locale)
                        Text(verbatim: safeDisplay)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(file.exists ? .secondary : .tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .hoverCard(safeDisplay)
                    }
                    .width(min: 170, ideal: 195)

                    TableColumn(QuotaL10n.string("detail.diagnostics.files.col.size", table: "Detail", locale: locale)) { file in
                        Text(verbatim: file.exists ? DiagnosticsFormatter.formatByteSize(file.byteSize) : file.missingStatusText(locale: locale))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(file.isMissingError ? Color.orange : (file.exists ? Color.primary : Color.secondary))
                    }
                    .width(min: 60, ideal: 68)

                    TableColumn(QuotaL10n.string("detail.diagnostics.files.col.modified", table: "Detail", locale: locale)) { file in
                        Text(verbatim: file.modifiedAt.map { DetailFormatting.formatLocalDateTime($0, locale: locale) } ?? "—")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 135, ideal: 148)
                }
                .id("diag-files-\(locale.identifier)")
                .frame(minHeight: 190, idealHeight: 220)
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
