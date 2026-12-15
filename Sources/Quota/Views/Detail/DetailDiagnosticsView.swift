import AppKit
import QuotaCore
import SwiftUI

struct DetailDiagnosticsView: View {
    let store: AppStore

    @State private var copiedRecently = false
    @State private var copyFeedbackTask: Task<Void, Never>?

    var body: some View {
        DetailPageScaffold(
            title: "数据源诊断"
        ) {
            HStack(spacing: 8) {
                Button("重新检查") {
                    Task {
                        await store.refreshDiagnostics(force: true)
                    }
                }
                .controlSize(.small)

                Button {
                    copySanitizedDiagnostics()
                } label: {
                    Label(copiedRecently ? "已拷贝" : "拷贝诊断摘要", systemImage: copiedRecently ? "checkmark" : "doc.on.doc")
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
                        Text("正在收集数据源诊断信息…")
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
                Text("命令行工具")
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
            ? "已关闭"
            : (info.resolvedPath.map { DiagnosticsFormatter.sanitizePath($0) } ?? "未检测到")
        let methodText = isDisabled ? "已关闭" : info.method.displayTitle(locale: store.locale)

        return HStack(spacing: 12) {
            Text(name)
                .font(.system(size: 13, weight: .semibold, design: .monospaced))
                .frame(width: 44, alignment: .leading)

            VStack(alignment: .leading, spacing: 2) {
                Text(pathText)
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(info.resolvedPath == nil || isDisabled ? .secondary : .primary)
                    .textSelection(.enabled)
                Text("发现方式：\(methodText)")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("重新探测") {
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
                Text("ocx 覆盖率与截断标志")
                    .font(.system(size: 14, weight: .semibold))

                HStack(spacing: 12) {
                    coverageBox(title: "今日（ocx usage today）", report: today)
                    coverageBox(title: "全部（ocx usage all）", report: all)
                }
            }
        }
    }

    @ViewBuilder
    private func coverageBox(title: String, report: UsageReport?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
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
                    Text("覆盖率 \(MetricFormatters.formatPercent(s.coverageRatio))（测得 \(MetricFormatters.formatTokensExact(Int64(s.measuredRequests))) / \(MetricFormatters.formatTokensExact(Int64(s.requests)))，未上报 \(MetricFormatters.formatTokensExact(Int64(s.unreportedRequests)))）")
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
                    Text("天数桶 \(report.days.count) · historyTruncated \(flagText(t.historyTruncated)) · entriesTruncated \(flagText(t.entriesTruncated)) · dropped \(t.entriesDropped) · usageIncomplete \(flagText(t.usageIncomplete))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .hoverCard(t.usageIncompleteReason.map { DiagnosticsFormatter.sanitizeDiagnosticText($0) } ?? "")
            } else {
                Text("尚未读取")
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
                Text("最近一次采集耗时与状态")
                    .font(.system(size: 14, weight: .semibold))

                Table(diag.sources) {
                    TableColumn("数据源") { entry in
                        Text(DiagnosticsFormatter.sanitizeDiagnosticText(entry.localizedLabel(locale: store.locale)))
                            .font(.system(size: 12, weight: .medium))
                    }
                    .width(min: 125, ideal: 145)

                    TableColumn("状态") { entry in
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
                            Text(DiagnosticsFormatter.sanitizeDiagnosticText(entry.localizedStatusText(locale: store.locale)))
                                .font(.system(size: 12))
                                .foregroundStyle(entry.isError ? Color.orange : Color.secondary)
                        }
                    }
                    .width(min: 130, ideal: 165)

                    TableColumn("耗时") { entry in
                        Text(entry.lastDurationMs.map { "\($0) ms" } ?? "—")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 58, ideal: 68)

                    TableColumn("最近成功时间") { entry in
                        Text(entry.fetchedAt.map { DetailFormatting.localDateTimeFormatter.string(from: $0) } ?? "—")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 130, ideal: 142)
                }
                .frame(minHeight: 200, idealHeight: 230)
            }
        }
    }

    private func localFilesTableSection(diag: DiagnosticsSnapshot) -> some View {
        DetailCard(reduceTransparency: store.reduceTransparency) {
            VStack(alignment: .leading, spacing: 8) {
                Text("本地数据文件")
                    .font(.system(size: 14, weight: .semibold))

                Table(diag.localFiles) {
                    TableColumn("项目") { file in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(DiagnosticsFormatter.sanitizeDiagnosticText(file.localizedLabel(locale: store.locale)))
                                .font(.system(size: 12, weight: .medium))
                            if let note = file.localizedNote(locale: store.locale) {
                                Text(DiagnosticsFormatter.sanitizeDiagnosticText(note))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .width(min: 125, ideal: 145)

                    TableColumn("路径") { file in
                        let safeDisplay = DiagnosticsFormatter.sanitizePath(file.displayPath)
                        Text(safeDisplay)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(file.exists ? .secondary : .tertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .hoverCard(safeDisplay)
                    }
                    .width(min: 170, ideal: 195)

                    TableColumn("大小") { file in
                        Text(file.exists ? DiagnosticsFormatter.formatByteSize(file.byteSize) : file.missingStatusText(locale: store.locale))
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(file.isMissingError ? Color.orange : (file.exists ? Color.primary : Color.secondary))
                    }
                    .width(min: 60, ideal: 68)

                    TableColumn("修改时间") { file in
                        Text(file.modifiedAt.map { DetailFormatting.localDateTimeFormatter.string(from: $0) } ?? "—")
                            .font(.system(size: 11))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    .width(min: 125, ideal: 135)
                }
                .frame(minHeight: 190, idealHeight: 220)
            }
        }
    }

    private func flagText(_ value: Bool) -> String {
        value ? "是" : "否"
    }

    private func copySanitizedDiagnostics() {
        Task {
            let summary = await store.buildSanitizedDiagnosticSummary()
            let finalSummary = DiagnosticsFormatter.finalizeForClipboard(summary)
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
