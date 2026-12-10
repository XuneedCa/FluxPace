import Charts
import FlowBlockCore
import SwiftUI

struct InsightsView: View {
    @Bindable var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                kpiGrid
                if appState.completions.isEmpty {
                    emptyStateCard
                } else {
                    insightsBanner
                    chartsSection
                    recentHistorySection
                }
            }
            .padding(20)
        }
        .navigationTitle("自适应洞察")
    }

    private var kpiGrid: some View {
        let cal = appState.calibration
        return LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ], spacing: 12) {
            kpiCard(
                title: "累计完成任务",
                value: "\(cal.totalCompletedCount)",
                subtitle: "持续记录越用越准",
                symbol: "checkmark.seal.fill",
                tint: .green
            )
            kpiCard(
                title: "全局校准系数",
                value: String(format: "%.2f×", cal.globalMultiplier),
                subtitle: cal.globalMultiplier > 1.05 ? "实际常超出预估" : (cal.globalMultiplier < 0.95 ? "推进快于预估" : "估算稳定"),
                symbol: "gauge.with.dots.needle.33percent",
                tint: .indigo
            )
            kpiCard(
                title: "平均估算准确度",
                value: String(format: "%.0f%%", cal.averageAccuracyPercent),
                subtitle: "基于校准后时长统计",
                symbol: "scope",
                tint: .teal
            )
            kpiCard(
                title: "黄金专注时段",
                value: cal.bestDeepWorkBucket?.shortName ?? "上午",
                subtitle: cal.procrastinationDangerBucket.map { "易拖延：\($0.shortName)" } ?? "深度工作优先排入",
                symbol: "bolt.fill",
                tint: .orange
            )
        }
    }

    private func kpiCard(title: String, value: String, subtitle: String, symbol: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Image(systemName: symbol)
                    .foregroundStyle(tint)
            }
            Text(value)
                .font(.system(size: 24, weight: .bold, design: .rounded).monospacedDigit())
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var emptyStateCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "chart.xyaxis.line")
                .font(.largeTitle)
                .foregroundStyle(.secondary)
            Text("完成第一个时间块后，这里将展示你的个人效率模型")
                .font(.headline)
            Text("FlowBlock 会追踪每类任务的预估 vs 实际耗时、以及不同时间段的拖延重排率，自动校准后续排期。")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Button("加载体验示例数据") {
                appState.loadSampleDemoData()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity)
        .padding(28)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var insightsBanner: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("个性化防拖延洞察", systemImage: "sparkles")
                .font(.subheadline.weight(.semibold))
            ForEach(appState.calibration.insights, id: \.self) { line in
                HStack(alignment: .top, spacing: 6) {
                    Text("•")
                        .foregroundStyle(.secondary)
                    Text(line)
                        .font(.caption)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var chartsSection: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                categoryMultiplierChart
                bucketEfficiencyChart
            }
            estimateVsActualTrendChart
        }
    }

    private var categoryMultiplierChart: some View {
        let items = TaskCategory.allCases.compactMap { cat -> CategoryCalibration? in
            guard let item = appState.calibration.categoryCalibrations[cat], item.sampleCount > 0 else { return nil }
            return item
        }

        return VStack(alignment: .leading, spacing: 8) {
            Text("分类时间校准系数 (1.0× 为基准)")
                .font(.subheadline.weight(.semibold))

            if items.isEmpty {
                Text("暂无分类样本")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(height: 180)
            } else {
                Chart {
                    RuleMark(x: .value("基准", 1.0))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(.secondary)

                    ForEach(items) { item in
                        BarMark(
                            x: .value("系数", item.multiplier),
                            y: .value("分类", item.category.displayName)
                        )
                        .foregroundStyle(item.multiplier > 1.15 ? Color.orange.gradient : Color.indigo.gradient)
                        .annotation(position: .trailing) {
                            Text(String(format: "%.2f× (%d)", item.multiplier, item.sampleCount))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .chartXScale(domain: 0.5...2.2)
                .frame(height: 190)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var bucketEfficiencyChart: some View {
        let orderedBuckets: [TimeBucket] = [.morning, .midday, .afternoon, .evening, .lateNight]
        let items = orderedBuckets.compactMap { appState.calibration.bucketEfficiencies[$0] }

        return VStack(alignment: .leading, spacing: 8) {
            Text("各时段专注效率分 (越高越适合深度工作)")
                .font(.subheadline.weight(.semibold))

            Chart(items) { eff in
                BarMark(
                    x: .value("时段", eff.bucket.shortName),
                    y: .value("效率分", eff.efficiencyScore)
                )
                .foregroundStyle(eff.sampleCount > 0 ? Color.teal.gradient : Color.secondary.opacity(0.35).gradient)
                .annotation(position: .top) {
                    Text(String(format: "%.0f", eff.efficiencyScore))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .chartYScale(domain: 0...105)
            .frame(height: 190)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var estimateVsActualTrendChart: some View {
        let recent = Array(appState.completions.sorted { $0.completedAt < $1.completedAt }.suffix(14))

        return VStack(alignment: .leading, spacing: 8) {
            Text("近期任务：原始预估 vs 实际耗时 (分钟)")
                .font(.subheadline.weight(.semibold))

            Chart {
                ForEach(Array(recent.enumerated()), id: \.element.id) { index, rec in
                    LineMark(
                        x: .value("序号", index + 1),
                        y: .value("分钟", rec.rawEstimatedMinutes),
                        series: .value("类型", "原始预估")
                    )
                    .foregroundStyle(.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))

                    LineMark(
                        x: .value("序号", index + 1),
                        y: .value("分钟", rec.actualMinutes),
                        series: .value("类型", "实际耗时")
                    )
                    .foregroundStyle(Color.accentColor)
                    .symbol(Circle())
                }
            }
            .chartForegroundStyleScale([
                "原始预估": Color.secondary,
                "实际耗时": Color.accentColor
            ])
            .frame(height: 180)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var recentHistorySection: some View {
        let recent = appState.completions.sorted { $0.completedAt > $1.completedAt }
        return VStack(alignment: .leading, spacing: 8) {
            Text("完成历史样本（可删除异常忘记关计时的记录）")
                .font(.subheadline.weight(.semibold))

            ForEach(recent) { rec in
                HStack(spacing: 10) {
                    Label(rec.category.displayName, systemImage: rec.category.symbolName)
                        .font(.caption)
                        .foregroundStyle(rec.category.tintColor)
                        .frame(width: 68, alignment: .leading)

                    Text(rec.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)

                    Spacer()

                    Text(rec.timeBucket.shortName)
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    Text("预估 \(rec.rawEstimatedMinutes)m → 实际 \(rec.actualMinutes)m")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(rec.actualMinutes > rec.rawEstimatedMinutes ? .orange : .green)

                    Button(role: .destructive) {
                        appState.deleteCompletionRecord(id: rec.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
