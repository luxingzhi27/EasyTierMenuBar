import AppKit
import SwiftUI

// MARK: - Shared Sizing Constants

enum PanelLayoutMetrics {
    static let panelWidth: CGFloat = 368
    static let panelPadding: CGFloat = 7
    static let cardSpacing: CGFloat = 5
    static let rowHeaderHeight: CGFloat = 36
    static let chartWidth: CGFloat = 74
    static let chartHeight: CGFloat = 24
    static let chartInset: CGFloat = 2
    static let chartCapacity = 24
    static let pillWidth: CGFloat = 68
    static let pillHeight: CGFloat = 28
    static let titleSlotWidth: CGFloat = 36
}

// MARK: - Row Header Primitives

struct ModuleHeaderIcon: View {
    let systemName: String
    let tint: Color
    let palette: PanelPalette

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: 14, weight: .semibold))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(tint)
            .shadow(
                color: palette.style == .liquidVivid ? tint.opacity(palette.isDark ? 0.48 : 0.22) : .clear,
                radius: 4
            )
            .frame(width: 18, height: 18)
    }
}

struct RowExpandChevronHint: View {
    let isVisible: Bool
    let isExpanded: Bool
    let palette: PanelPalette

    var body: some View {
        Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
            .font(.system(size: 8.5, weight: .bold))
            .foregroundStyle(palette.captionText.opacity(0.8))
            .opacity(isVisible ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .animation(.easeOut(duration: 0.12), value: isVisible)
    }
}

struct MetricLabelPill: View {
    let title: String
    let value: String
    let palette: PanelPalette
    var valueColor: Color? = nil

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(palette.captionText)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(valueColor ?? palette.valueText)
                .lineLimit(1)
                .minimumScaleFactor(0.76)
        }
        .padding(.horizontal, 5)
        .frame(width: PanelLayoutMetrics.pillWidth, height: PanelLayoutMetrics.pillHeight)
    }
}

struct PairedHeaderReadings<Content: View>: View {
    let palette: PanelPalette
    var divided: Bool = true
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: max(6, palette.style.rowRadius - 4),
            style: .continuous
        )
        HStack(spacing: 2) {
            content()
        }
        .padding(.horizontal, 2)
        .background(palette.rowGrooveFill, in: shape)
        .overlay {
            if divided {
                Rectangle()
                    .fill(palette.captionText.opacity(0.24))
                    .frame(width: 0.5, height: 16)
                    .allowsHitTesting(false)
            }
        }
    }
}

// MARK: - 24-Slot Mini History Chart (Bar / Line)

struct PanelHistoryChart: View {
    let samples: [Double]
    let tint: Color
    let palette: PanelPalette
    var style: HistoryChartStyle = .bars
    var fixedCeiling: Double? = nil

    private static let plot = CGRect(
        x: 0,
        y: 0,
        width: PanelLayoutMetrics.chartWidth,
        height: PanelLayoutMetrics.chartHeight
    ).insetBy(dx: PanelLayoutMetrics.chartInset, dy: PanelLayoutMetrics.chartInset)

    private static let step = plot.width / CGFloat(PanelLayoutMetrics.chartCapacity)

    private static let guides = Path { path in
        path.move(to: CGPoint(x: plot.minX, y: plot.minY))
        path.addLine(to: CGPoint(x: plot.minX, y: plot.maxY))
        path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
    }

    private var upperBound: Double {
        if let fixedCeiling, fixedCeiling > 0 { return fixedCeiling }
        let peak = samples.suffix(PanelLayoutMetrics.chartCapacity).max() ?? 0
        return max(20, peak * 1.15)
    }

    var body: some View {
        ZStack {
            Self.guides.stroke(palette.secondaryText.opacity(0.42), lineWidth: 0.75)
            switch style {
            case .bars: barsView
            case .line: lineView
            }
        }
        .frame(width: PanelLayoutMetrics.chartWidth, height: PanelLayoutMetrics.chartHeight)
        .accessibilityHidden(true)
    }

    private var barsView: some View {
        let values = Array(samples.suffix(PanelLayoutMetrics.chartCapacity))
        let ceiling = upperBound
        let start = Self.plot.maxX - Self.step * CGFloat(values.count)
        let width = max(0.8, Self.step - 0.85)

        var history = Path()
        var latest = Path()
        var zeros = Path()

        for (index, value) in values.enumerated() {
            let x = start + CGFloat(index) * Self.step + 0.4
            let clamped = max(0, value)
            if clamped < 0.05 {
                zeros.move(to: CGPoint(x: x, y: Self.plot.maxY))
                zeros.addLine(to: CGPoint(x: x + width, y: Self.plot.maxY))
                continue
            }

            let fraction = min(1, max(0.06, clamped / ceiling))
            let barHeight = Self.plot.height * fraction
            let rect = CGRect(x: x, y: Self.plot.maxY - barHeight, width: width, height: barHeight)
            if index == values.count - 1 {
                latest.addRoundedRect(in: rect, cornerSize: CGSize(width: 0.6, height: 0.6))
            } else {
                history.addRoundedRect(in: rect, cornerSize: CGSize(width: 0.6, height: 0.6))
            }
        }

        return ZStack {
            history.fill(tint.opacity(0.72))
            latest.fill(tint)
            zeros.stroke(tint.opacity(0.75), lineWidth: 1.1)
        }
    }

    private var lineView: some View {
        let values = Array(samples.suffix(PanelLayoutMetrics.chartCapacity))
        let ceiling = upperBound
        let startSlot = PanelLayoutMetrics.chartCapacity - values.count

        var stroke = Path()
        var area = Path()
        var lastPoint: CGPoint?

        for (offset, value) in values.enumerated() {
            let slot = startSlot + offset
            let fraction = min(1, max(0, value / ceiling))
            let point = CGPoint(
                x: Self.plot.minX + (CGFloat(slot) + 0.5) * Self.step,
                y: Self.plot.maxY - Self.plot.height * fraction
            )
            if offset == 0 {
                stroke.move(to: point)
                area.move(to: CGPoint(x: point.x, y: Self.plot.maxY))
                area.addLine(to: point)
            } else {
                stroke.addLine(to: point)
                area.addLine(to: point)
            }
            lastPoint = point
        }

        if let lastPoint {
            area.addLine(to: CGPoint(x: lastPoint.x, y: Self.plot.maxY))
            area.closeSubpath()
        }

        return ZStack {
            area.fill(
                LinearGradient(
                    colors: [tint.opacity(0.28), tint.opacity(0.02)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            stroke.stroke(tint, style: StrokeStyle(lineWidth: 1.35, lineCap: .round, lineJoin: .round))
            if let lastPoint {
                Path(ellipseIn: CGRect(x: lastPoint.x - 1.6, y: lastPoint.y - 1.6, width: 3.2, height: 3.2))
                    .fill(tint)
            }
        }
    }
}

// MARK: - Metric Detail Grid & Copyable Tiles

struct DetailTileItem: Identifiable, Equatable {
    let id: String
    let label: String
    let value: String
    var valueColor: Color? = nil
    var monospaced: Bool = true
    var copyValue: String? = nil
    var span: Int = 1
}

struct MetricDetailGrid: View {
    let items: [DetailTileItem]
    let palette: PanelPalette
    let onCopy: (String) -> Void

    private var rows: [[DetailTileItem]] {
        var result: [[DetailTileItem]] = []
        var pendingHalf: DetailTileItem?

        for item in items {
            if item.span >= 2 {
                if let half = pendingHalf {
                    result.append([half])
                    pendingHalf = nil
                }
                result.append([item])
            } else if let half = pendingHalf {
                result.append([half, item])
                pendingHalf = nil
            } else {
                pendingHalf = item
            }
        }

        if let trailing = pendingHalf {
            result.append([trailing])
        }
        return result
    }

    var body: some View {
        VStack(spacing: 5) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 5) {
                    ForEach(row) { item in
                        MetricTile(item: item, palette: palette, onCopy: onCopy)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }
}

struct MetricTile: View {
    let item: DetailTileItem
    let palette: PanelPalette
    let onCopy: (String) -> Void

    @State private var copied = false
    @State private var hovering = false

    private var isCopyable: Bool {
        guard let copyValue = item.copyValue else { return false }
        return !copyValue.isEmpty && copyValue != "—"
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        let calmColor = palette.directTint

        Group {
            if isCopyable {
                Button {
                    triggerCopy()
                } label: {
                    tileContent(calmColor: calmColor)
                }
                .buttonStyle(.plain)
                .onHover { isOver in
                    hovering = isOver
                    if isOver {
                        NSCursor.pointingHand.set()
                    } else {
                        NSCursor.arrow.set()
                    }
                }
                .accessibilityHint("点击复制 \(item.label)")
            } else {
                tileContent(calmColor: calmColor)
            }
        }
        .background {
            shape.fill(
                copied
                    ? calmColor.opacity(0.16)
                    : (hovering && isCopyable ? palette.rowGrooveFill : palette.trackFill)
            )
        }
        .overlay {
            if copied {
                shape.strokeBorder(calmColor.opacity(0.55), lineWidth: 0.75)
            } else if hovering && isCopyable {
                shape.strokeBorder(palette.captionText.opacity(0.25), lineWidth: 0.5)
            }
        }
        .animation(.easeOut(duration: 0.14), value: copied)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private func tileContent(calmColor: Color) -> some View {
        ZStack {
            HStack(spacing: 4) {
                Text(item.label)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(palette.captionText)
                    .lineLimit(1)
                    .layoutPriority(1)

                Spacer(minLength: 4)

                Text(item.value)
                    .font(
                        item.monospaced
                            ? .system(size: 11, weight: .semibold, design: .monospaced)
                            : .system(size: 11, weight: .semibold)
                    )
                    .monospacedDigit()
                    .foregroundStyle(item.valueColor ?? palette.valueText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .opacity(copied ? 0 : 1)

            if copied {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                    Text("已复制")
                        .font(.system(size: 10.5, weight: .semibold))
                }
                .foregroundStyle(calmColor)
            }
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
    }

    private func triggerCopy() {
        guard let value = item.copyValue else { return }
        onCopy(value)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
            copied = false
        }
    }
}

// MARK: - Inline Copyable IP Pill (used inside PeerRow)

struct CopyableIPBadge: View {
    let ip: String
    let palette: PanelPalette
    let onCopy: (String) -> Void

    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 5, style: .continuous)
        Button {
            onCopy(ip)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.15) {
                copied = false
            }
        } label: {
            HStack(spacing: 3) {
                if copied {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8.5, weight: .bold))
                    Text("已复制")
                        .font(.system(size: 9.5, weight: .semibold))
                } else {
                    Text(ip)
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                    if hovering {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 8))
                            .opacity(0.75)
                    }
                }
            }
            .foregroundStyle(copied ? palette.directTint : palette.captionText)
            .padding(.horizontal, hovering || copied ? 5 : 0)
            .padding(.vertical, 1)
            .background(
                copied
                    ? palette.directTint.opacity(0.14)
                    : (hovering ? palette.rowGrooveFill : .clear),
                in: shape
            )
        }
        .buttonStyle(.plain)
        .onHover { isOver in
            hovering = isOver
            if isOver {
                NSCursor.pointingHand.set()
            } else {
                NSCursor.arrow.set()
            }
        }
        .accessibilityHint("点击复制 IP：\(ip)")
        .animation(.easeOut(duration: 0.12), value: copied)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

// MARK: - Header & Footer Button Styles

struct QuickIconButtonStyle: ButtonStyle {
    let tint: Color
    let active: Bool
    let palette: PanelPalette
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        let bgOpacity: Double = configuration.isPressed
            ? 0.24
            : (active ? 0.18 : (hovering ? (palette.isDark ? 0.12 : 0.10) : 0))

        configuration.label
            .foregroundStyle(active ? palette.accentPrimary : (hovering ? palette.primaryText : tint))
            .frame(width: 24, height: 22)
            .background(shape.fill((active ? palette.accentPrimary : tint).opacity(bgOpacity)))
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.91 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }
    }
}

struct PanelFooterButtonStyle: ButtonStyle {
    let palette: PanelPalette
    var accentTint: Color? = nil
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        let radius = max(9, palette.style.rowRadius - 1)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tint = accentTint ?? palette.secondaryText

        let baseLabel = configuration.label
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(accentTint ?? (hovering ? palette.primaryText : palette.secondaryText))
            .frame(maxWidth: .infinity, minHeight: 32)
            .contentShape(shape)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }

        if #available(macOS 26.0, *), palette.style == .liquidVivid {
            let glassTint = (accentTint ?? palette.accentPrimary)
                .opacity(hovering ? 0.22 : (accentTint != nil ? 0.14 : 0.06))
            baseLabel
                .glassEffect(.regular.tint(glassTint).interactive(), in: shape)
        } else {
            let fillOpacity = configuration.isPressed
                ? 0.20
                : (hovering ? 0.12 : (accentTint != nil ? 0.06 : 0.03))
            baseLabel
                .background {
                    ZStack {
                        PanelRowMaterial(cornerRadius: radius)
                            .opacity(0.7)
                        shape.fill(tint.opacity(fillOpacity))
                    }
                    .clipShape(shape)
                }
                .overlay {
                    shape.strokeBorder(
                        accentTint?.opacity(hovering ? 0.45 : 0.26) ?? palette.cardBorderColor,
                        lineWidth: 0.6
                    )
                }
        }
    }
}
