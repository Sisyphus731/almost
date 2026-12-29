import AppKit
import SwiftUI

/// Precision instrument hardware monitor dashboard (iStat Menus × Apple Activity Monitor aesthetic).
/// Strictly neutral adaptive glass cards (zero candy pastel fills, zero 🌡️ emoji) with
/// monochrome SF Symbols, 6px semantic status dots, tabular monospace metrics, and smooth sparklines.
public struct SystemMonitorDashboardView: View {
    @ObservedObject var monitorService: SystemMonitorService
    @ObservedObject var featureToggles: FeatureToggles
    public var compactLayout: Bool

    @Environment(\.colorScheme) private var colorScheme

    public init(
        monitorService: SystemMonitorService = .shared,
        featureToggles: FeatureToggles = .shared,
        compactLayout: Bool = false
    ) {
        self.monitorService = monitorService
        self.featureToggles = featureToggles
        self.compactLayout = compactLayout
    }

    private var snap: SystemMetricsSnapshot {
        monitorService.snapshot
    }

    public var body: some View {
        if compactLayout {
            VStack(alignment: .leading, spacing: 8) {
                cpuInstrumentCard
                gpuInstrumentCard
                temperatureInstrumentCard
                memoryInstrumentCard
            }
        } else {
            let columns = [
                GridItem(.flexible(), spacing: 12),
                GridItem(.flexible(), spacing: 12)
            ]
            LazyVGrid(columns: columns, spacing: 12) {
                cpuInstrumentCard
                gpuInstrumentCard
                temperatureInstrumentCard
                memoryInstrumentCard
            }
        }
    }

    // MARK: - Neutral Adaptive Instrument Card Container

    private func instrumentCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        let fill: Color = compactLayout
            ? Color.white.opacity(0.05)
            : (colorScheme == .dark ? Color.white.opacity(0.048) : Color(nsColor: .controlBackgroundColor))
        let border: Color = compactLayout
            ? Color.white.opacity(0.11)
            : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))

        return content()
            .padding(compactLayout ? 10 : 13)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                shape
                    .fill(fill)
                    .shadow(
                        color: (!compactLayout && colorScheme == .light) ? Color.black.opacity(0.03) : .clear,
                        radius: 2,
                        x: 0,
                        y: 1
                    )
            )
            .overlay(
                shape
                    .strokeBorder(border, lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
    }

    private func instrumentHeader(
        symbolName: String,
        title: String,
        subtitle: String? = nil,
        statusColor: Color,
        statusLabel: String? = nil,
        isPinned: Bool,
        pinHelp: String,
        onTogglePin: @escaping () -> Void
    ) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbolName)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 16, alignment: .center)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let statusLabel {
                HStack(spacing: 4) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 5.5, height: 5.5)
                    Text(statusLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(statusColor == DesignTokens.SemanticColor.normal ? .secondary : statusColor)
                        .lineLimit(1)
                }
                .padding(.horizontal, 6.5)
                .padding(.vertical, 2.5)
                .background(
                    Capsule()
                        .fill(
                            statusColor == DesignTokens.SemanticColor.normal
                                ? Color.primary.opacity(0.06)
                                : statusColor.opacity(colorScheme == .dark ? 0.16 : 0.12)
                        )
                )
            } else {
                Circle()
                    .fill(statusColor)
                    .frame(width: 6, height: 6)
            }

            InstrumentMenuBarPinButton(
                isPinned: isPinned,
                helpText: pinHelp,
                action: onTogglePin
            )
        }
    }

    // MARK: - 1. CPU Instrument Card (Minimal: Total %, Status Dot, Sparkline, Top 2 CPU Processes)

    private var cpuInstrumentCard: some View {
        let cpuColor = DesignTokens.SemanticColor.statusColor(forPercentage: snap.cpuUsagePercent)
        let lineColor: Color = (cpuColor == DesignTokens.SemanticColor.normal) ? Color.accentColor : cpuColor

        return instrumentCard {
            VStack(alignment: .leading, spacing: 10) {
                instrumentHeader(
                    symbolName: "cpu",
                    title: "CPU 处理器",
                    statusColor: cpuColor,
                    isPinned: featureToggles.showCPUInMenuBar,
                    pinHelp: "在顶部菜单栏显示 CPU 占用率"
                ) {
                    featureToggles.showCPUInMenuBar.toggle()
                }

                Text(SystemMonitorFormatter.formatPercentage(snap.cpuUsagePercent))
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                LiquidGlassSparklineView(
                    samples: snap.cpuHistory,
                    color: lineColor,
                    minValue: 0,
                    maxValue: 100
                )
                .frame(height: 46)

                HStack(spacing: 5) {
                    Text("Top")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.tertiary)

                    if snap.topProcesses.isEmpty {
                        Text("采样中…")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(snap.topProcesses.prefix(2)) { proc in
                            processMetricPill(
                                name: proc.name,
                                value: String(format: "%.1f%%", proc.cpuPercent)
                            )
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            }
        }
    }

    // MARK: - 2. GPU Instrument Card (Minimal: Total %, Status Dot, Sparkline, Recent Peak)

    private var gpuInstrumentCard: some View {
        let gpuColor = DesignTokens.SemanticColor.statusColor(forPercentage: snap.gpuUsagePercent)
        let lineColor: Color = (gpuColor == DesignTokens.SemanticColor.normal) ? Color.accentColor : gpuColor

        return instrumentCard {
            VStack(alignment: .leading, spacing: 10) {
                instrumentHeader(
                    symbolName: "cube.transparent",
                    title: "GPU 图形核心",
                    statusColor: gpuColor,
                    isPinned: featureToggles.showGPUInMenuBar,
                    pinHelp: "在顶部菜单栏显示 GPU 占用率"
                ) {
                    featureToggles.showGPUInMenuBar.toggle()
                }

                Text(SystemMonitorFormatter.formatPercentage(snap.gpuUsagePercent))
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                LiquidGlassSparklineView(
                    samples: snap.gpuHistory,
                    color: lineColor,
                    minValue: 0,
                    maxValue: 100
                )
                .frame(height: 46)

                HStack(spacing: 8) {
                    metricMicroStat(
                        label: "近期峰值",
                        value: SystemMonitorFormatter.formatPercentage(snap.gpuHistory.max() ?? snap.gpuUsagePercent)
                    )
                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            }
        }
    }

    // MARK: - 3. Chip Temperature Instrument Card (Minimal: Composite °C, Status, Sparkline, Recent Peak)

    private var temperatureInstrumentCard: some View {
        let cpuTemp = snap.cpuTemperatureCelsius ?? snap.gpuTemperatureCelsius
        let tempColor = cpuTemp.map { DesignTokens.SemanticColor.temperatureColor(celsius: $0) }
            ?? DesignTokens.SemanticColor.normal
        let lineColor: Color = (tempColor == DesignTokens.SemanticColor.normal)
            ? Color(red: 0.24, green: 0.68, blue: 0.88)
            : tempColor
        let tempStatusText: String = {
            guard let t = cpuTemp else { return "采样中" }
            if t >= 88 { return "高温" }
            if t >= 70 { return "偏热" }
            return "正常"
        }()

        return instrumentCard {
            VStack(alignment: .leading, spacing: 10) {
                instrumentHeader(
                    symbolName: "thermometer.medium",
                    title: "芯片温度",
                    statusColor: tempColor,
                    statusLabel: tempStatusText,
                    isPinned: featureToggles.showTemperatureInMenuBar,
                    pinHelp: "在顶部菜单栏显示芯片温度"
                ) {
                    featureToggles.showTemperatureInMenuBar.toggle()
                }

                Text(SystemMonitorFormatter.formatTemperature(cpuTemp))
                    .font(.system(size: 24, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .contentTransition(.numericText())

                LiquidGlassSparklineView(
                    samples: snap.temperatureHistory,
                    color: lineColor,
                    minValue: 25,
                    maxValue: 105,
                    warningThreshold: 70
                )
                .frame(height: 46)

                HStack(spacing: 8) {
                    metricMicroStat(
                        label: "近期峰值",
                        value: SystemMonitorFormatter.formatTemperature(snap.temperatureHistory.max() ?? cpuTemp)
                    )
                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            }
        }
    }

    // MARK: - 4. Memory & Pressure Instrument Card (Pressure, Used/Total, Free, Bar, Sparkline, Top 2 Apps)

    private var memoryInstrumentCard: some View {
        let pressure = snap.memoryPressure
        let pressureColor = pressure.semanticColor
        let lineColor: Color = (pressure == .normal) ? Color.accentColor : pressureColor
        let memoryPairText = SystemMonitorFormatter.formatMemoryPair(
            usedBytes: snap.memoryUsedBytes,
            totalBytes: snap.memoryTotalBytes
        )

        return instrumentCard {
            VStack(alignment: .leading, spacing: 9) {
                instrumentHeader(
                    symbolName: "memorychip",
                    title: "内存与压力",
                    subtitle: memoryPairText,
                    statusColor: pressureColor,
                    statusLabel: pressure.label,
                    isPinned: featureToggles.showMemoryInMenuBar,
                    pinHelp: "在顶部菜单栏显示内存占用"
                ) {
                    featureToggles.showMemoryInMenuBar.toggle()
                }

                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(SystemMonitorFormatter.formatPercentage(snap.memoryUsagePercent))
                        .font(.system(size: 24, weight: .semibold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(pressure == .normal ? .primary : pressureColor)
                        .contentTransition(.numericText())

                    Text(String(format: "可用 %.1f GB", max(0, snap.memoryTotalGB - snap.memoryUsedGB)))
                        .font(.system(size: 10.5, weight: .regular, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 0)
                }

                MemoryUsageProgressBar(
                    usagePercent: snap.memoryUsagePercent,
                    pressureColor: pressure == .normal ? Color.accentColor : pressureColor
                )
                .frame(height: 6)

                LiquidGlassSparklineView(
                    samples: snap.memoryHistory,
                    color: lineColor,
                    minValue: 0,
                    maxValue: 100,
                    warningThreshold: 78
                )
                .frame(height: 36)

                HStack(spacing: 5) {
                    Text("Top")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.tertiary)

                    if snap.topMemoryProcesses.isEmpty {
                        Text("采样中…")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(snap.topMemoryProcesses.prefix(2)) { proc in
                            processMetricPill(
                                name: proc.name,
                                value: SystemMonitorFormatter.formatMemoryFootprint(proc.memoryBytes)
                            )
                        }
                    }

                    Spacer(minLength: 0)
                }
                .frame(height: 20)
            }
        }
    }

    private func processMetricPill(name: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(name)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            Capsule().fill(Color.primary.opacity(colorScheme == .dark ? 0.07 : 0.05))
        )
    }

    private func metricMicroStat(label: String, value: String) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(.tertiary)
            Text(value)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
    }
}

// MARK: - Precision Neutral Sparkline View

public struct LiquidGlassSparklineView: View {
    public let samples: [Double]
    public let color: Color
    public var minValue: Double = 0
    public var maxValue: Double = 100
    public var warningThreshold: Double? = nil

    @Environment(\.colorScheme) private var colorScheme

    public init(
        samples: [Double],
        color: Color,
        minValue: Double = 0,
        maxValue: Double = 100,
        warningThreshold: Double? = nil
    ) {
        self.samples = samples
        self.color = color
        self.minValue = minValue
        self.maxValue = maxValue
        self.warningThreshold = warningThreshold
    }

    private var normalizedPoints: [Double] {
        let range = max(1.0, maxValue - minValue)
        let source = samples.isEmpty ? [minValue, minValue] : (samples.count == 1 ? [samples[0], samples[0]] : samples)
        return source.map { val in
            let clamped = min(maxValue, max(minValue, val))
            return (clamped - minValue) / range
        }
    }

    public var body: some View {
        GeometryReader { geo in
            let pts = points(in: geo.size)
            let linePath = Self.smoothPath(through: pts)
            let areaPath = Self.closedAreaPath(from: linePath, points: pts, size: geo.size)

            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.035) : Color.black.opacity(0.025))
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .strokeBorder(
                                colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06),
                                lineWidth: 0.5
                            )
                    )

                // Mid reference line
                Path { path in
                    let midY = geo.size.height * 0.5
                    path.move(to: CGPoint(x: 4, y: midY))
                    path.addLine(to: CGPoint(x: geo.size.width - 4, y: midY))
                }
                .stroke(
                    Color.primary.opacity(0.07),
                    style: StrokeStyle(lineWidth: 0.6, dash: [3, 3])
                )

                // Optional amber warning threshold dashed line
                if let threshold = warningThreshold {
                    let norm = min(1.0, max(0.0, (threshold - minValue) / max(1.0, maxValue - minValue)))
                    let y = 4 + max(1, geo.size.height - 8) * (1.0 - CGFloat(norm))
                    Path { path in
                        path.move(to: CGPoint(x: 4, y: y))
                        path.addLine(to: CGPoint(x: geo.size.width - 4, y: y))
                    }
                    .stroke(
                        DesignTokens.SemanticColor.warning.opacity(0.45),
                        style: StrokeStyle(lineWidth: 0.8, dash: [3, 3])
                    )
                }

                areaPath
                    .fill(
                        LinearGradient(
                            colors: [
                                color.opacity(colorScheme == .dark ? 0.24 : 0.16),
                                color.opacity(0.01)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                linePath
                    .stroke(
                        color,
                        style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
                    )

                if let last = pts.last {
                    Circle()
                        .fill(color)
                        .frame(width: 5, height: 5)
                        .position(last)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        let values = normalizedPoints
        let count = values.count
        guard count >= 2 else { return [] }

        let insetX: CGFloat = 5
        let insetY: CGFloat = 5
        let usableWidth = max(1, size.width - insetX * 2)
        let usableHeight = max(1, size.height - insetY * 2)

        return values.enumerated().map { index, norm in
            let progressX = CGFloat(index) / CGFloat(max(1, count - 1))
            let x = insetX + progressX * usableWidth
            let y = insetY + usableHeight * (1.0 - CGFloat(min(1.0, max(0.04, norm))))
            return CGPoint(x: x, y: y)
        }
    }

    private static func smoothPath(through points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)

        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }

        for i in 1..<points.count {
            let p0 = points[i - 1]
            let p1 = points[i]
            let midX = (p0.x + p1.x) * 0.5
            path.addCurve(
                to: p1,
                control1: CGPoint(x: midX, y: p0.y),
                control2: CGPoint(x: midX, y: p1.y)
            )
        }
        return path
    }

    private static func closedAreaPath(from linePath: Path, points: [CGPoint], size: CGSize) -> Path {
        guard let first = points.first, let last = points.last else { return Path() }
        var area = linePath
        area.addLine(to: CGPoint(x: last.x, y: size.height))
        area.addLine(to: CGPoint(x: first.x, y: size.height))
        area.closeSubpath()
        return area
    }
}

// MARK: - Subcomponents

private struct MemoryUsageProgressBar: View {
    let usagePercent: Double
    let pressureColor: Color

    var body: some View {
        GeometryReader { geo in
            let ratio = min(1.0, max(0.03, usagePercent / 100.0))
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.09))
                Capsule()
                    .fill(pressureColor)
                    .frame(width: max(4, geo.size.width * ratio))
            }
        }
    }
}

private struct InstrumentMenuBarPinButton: View {
    let isPinned: Bool
    let helpText: String
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            Image(systemName: isPinned ? "pin.fill" : "pin")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isPinned ? Color.accentColor : Color.secondary.opacity(0.65))
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(
                            isPinned
                                ? Color.accentColor.opacity(colorScheme == .dark ? 0.18 : 0.12)
                                : Color.primary.opacity(0.05)
                        )
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help("\(helpText)（当前：\(isPinned ? "已常驻菜单栏" : "未显示")）")
    }
}
