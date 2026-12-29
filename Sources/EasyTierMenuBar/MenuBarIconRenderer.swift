import AppKit
import SwiftUI

@MainActor
enum MenuBarIconRenderer {
    private struct CacheKey: Hashable {
        let mode: MenuBarDisplayMode
        let healthBucket: Int
        let scoreBucket: Int
        let severityKey: Int
        let preset: ColorPalettePreset
        let darkMode: Bool
        let increaseContrast: Bool
        let line1: String
        let line2: String
    }

    private static var cache: [CacheKey: NSImage] = [:]
    private static let maxCacheEntries = 48

    static func statusImage(
        for monitor: ServiceMonitor,
        settings: AppSettings,
        button: NSStatusBarButton?
    ) -> NSImage {
        let appearance = button?.effectiveAppearance ?? NSApp.effectiveAppearance
        let matched = appearance.bestMatch(from: [.darkAqua, .aqua])
        let isDark = matched == .darkAqua
        let increaseContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast

        let mode = settings.menuBarDisplayMode
        if mode == .iconOnly {
            let symbol = NSImage(
                systemSymbolName: monitor.health.symbolName,
                accessibilityDescription: monitor.health.title
            ) ?? NSImage()
            symbol.isTemplate = true
            return symbol
        }

        let palette = PanelPalette(
            colorScheme: isDark ? .dark : .light,
            style: settings.panelStyle,
            preset: settings.colorPalette,
            intensity: settings.colorIntensity
        )

        let scoreBucket = Int((monitor.menuBarRingScore / 4.0).rounded()) * 4
        let severityKey: Int = switch monitor.menuBarRingSeverity {
        case .neutral: 0
        case .calm: 1
        case .warning: 2
        case .critical: 3
        }
        let healthBucket: Int = switch monitor.health {
        case .checking: 0
        case .running: 1
        case .degraded: 2
        case .stopped: 3
        case .notInstalled: 4
        }

        let (line1, line2) = formattedLines(for: monitor, mode: mode)
        let key = CacheKey(
            mode: mode,
            healthBucket: healthBucket,
            scoreBucket: scoreBucket,
            severityKey: severityKey,
            preset: settings.colorPalette,
            darkMode: isDark,
            increaseContrast: increaseContrast,
            line1: line1,
            line2: line2
        )

        if let cached = cache[key] {
            return cached
        }

        let image: NSImage
        switch mode {
        case .ring:
            image = renderRingImage(
                score: Double(scoreBucket),
                health: monitor.health,
                severity: monitor.menuBarRingSeverity,
                palette: palette,
                isDark: isDark,
                increaseContrast: increaseContrast
            )
        case .inline:
            image = renderInlineImage(
                text: line1,
                severity: monitor.menuBarRingSeverity,
                palette: palette,
                isDark: isDark
            )
        case .compact:
            image = renderCompactImage(
                topText: line1,
                bottomText: line2,
                severity: monitor.menuBarRingSeverity,
                palette: palette,
                isDark: isDark
            )
        case .iconOnly:
            image = NSImage()
        }

        image.isTemplate = false
        if cache.count >= maxCacheEntries, let firstKey = cache.keys.first {
            cache.removeValue(forKey: firstKey)
        }
        cache[key] = image
        return image
    }

    private static func formattedLines(
        for monitor: ServiceMonitor,
        mode: MenuBarDisplayMode
    ) -> (String, String) {
        switch mode {
        case .ring, .iconOnly:
            return ("", "")
        case .inline:
            guard monitor.health == .running else {
                return (monitor.health.shortLabel, "")
            }
            let count = "\(monitor.remotePeers.count)"
            if let avg = monitor.averageLatencyMS {
                return ("\(count) · \(Int(avg.rounded()))ms", "")
            }
            return ("\(count) 节点", "")
        case .compact:
            guard monitor.health == .running else {
                return ("ET", monitor.health.shortLabel)
            }
            let up = RateFormatter.compactMenuBarRate(bytesPerSecond: monitor.totalTxRate)
            let down = RateFormatter.compactMenuBarRate(bytesPerSecond: monitor.totalRxRate)
            return ("↑\(up)", "↓\(down)")
        }
    }

    // MARK: - Ring Mode

    private static func renderRingImage(
        score: Double,
        health: ServiceHealth,
        severity: MonitorSeverity,
        palette: PanelPalette,
        isDark: Bool,
        increaseContrast: Bool
    ) -> NSImage {
        let size = NSSize(width: 21, height: 21)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGraphicsContext.current?.imageInterpolation = .high
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let ringSize: CGFloat = 13.0
            let ringRect = NSRect(
                x: center.x - ringSize / 2,
                y: center.y - ringSize / 2,
                width: ringSize,
                height: ringSize
            )

            let ink: NSColor = isDark ? .white : .black
            let trackAlpha: CGFloat = increaseContrast ? 0.50 : (isDark ? 0.32 : 0.26)
            let trackColor = ink.withAlphaComponent(trackAlpha)

            let normalized = min(1.0, max(0.0, score / 100.0))
            let progress = health == .running
                ? min(0.89, max(0.08, 0.08 + normalized * 0.81))
                : (health == .degraded ? 0.25 : 0.08)
            let endAngle = 90 - CGFloat(progress * 360)

            let activeArcColor: NSColor
            if health == .stopped || health == .notInstalled {
                activeArcColor = ink.withAlphaComponent(0.38)
            } else {
                activeArcColor = ink.withAlphaComponent(increaseContrast ? 1.0 : 0.94)
            }

            drawArc(
                in: ringRect,
                startAngle: endAngle,
                endAngle: -270,
                lineWidth: increaseContrast ? 1.5 : 1.35,
                lineCapStyle: .butt,
                color: trackColor
            )
            drawArc(
                in: ringRect,
                startAngle: 90,
                endAngle: endAngle,
                lineWidth: 2.1,
                lineCapStyle: .round,
                color: activeArcColor
            )

            let coreSize: CGFloat = 4.2
            let backplateSize: CGFloat = coreSize + 1.6
            let backplateColor = isDark
                ? NSColor.black.withAlphaComponent(0.60)
                : NSColor.white.withAlphaComponent(0.80)
            backplateColor.setFill()
            NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - backplateSize / 2,
                    y: center.y - backplateSize / 2,
                    width: backplateSize,
                    height: backplateSize
                )
            ).fill()

            NSColor(palette.severityTint(for: severity)).setFill()
            NSBezierPath(
                ovalIn: NSRect(
                    x: center.x - coreSize / 2,
                    y: center.y - coreSize / 2,
                    width: coreSize,
                    height: coreSize
                )
            ).fill()

            return true
        }
        return image
    }

    // MARK: - Inline Metric Mode (Static Width)

    private static func renderInlineImage(
        text: String,
        severity: MonitorSeverity,
        palette: PanelPalette,
        isDark: Bool
    ) -> NSImage {
        let width: CGFloat = 68
        let height: CGFloat = 20
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            let dotSize: CGFloat = 6.5
            let dotRect = NSRect(x: 4, y: (rect.height - dotSize) / 2, width: dotSize, height: dotSize)
            NSColor(palette.severityTint(for: severity)).setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            let ink: NSColor = isDark ? .white : .black
            let font = NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: ink.withAlphaComponent(0.92),
            ]
            let attr = NSAttributedString(string: text, attributes: attrs)
            let textSize = attr.size()
            let textRect = NSRect(
                x: dotRect.maxX + 5,
                y: (rect.height - textSize.height) / 2 - 0.5,
                width: rect.width - dotRect.maxX - 7,
                height: textSize.height
            )
            attr.draw(in: textRect)
            return true
        }
        return image
    }

    // MARK: - Compact Two-Row Mode (Static Width)

    private static func renderCompactImage(
        topText: String,
        bottomText: String,
        severity: MonitorSeverity,
        palette: PanelPalette,
        isDark: Bool
    ) -> NSImage {
        let width: CGFloat = 58
        let height: CGFloat = 22
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { rect in
            let dotSize: CGFloat = 5.5
            let dotRect = NSRect(x: 3, y: (rect.height - dotSize) / 2, width: dotSize, height: dotSize)
            NSColor(palette.severityTint(for: severity)).setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            let ink: NSColor = isDark ? .white : .black
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .right

            let topFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .medium)
            let bottomFont = NSFont.monospacedDigitSystemFont(ofSize: 8.5, weight: .semibold)

            let topAttr = NSAttributedString(
                string: topText,
                attributes: [
                    .font: topFont,
                    .foregroundColor: ink.withAlphaComponent(0.75),
                    .paragraphStyle: paragraph,
                ]
            )
            let bottomAttr = NSAttributedString(
                string: bottomText,
                attributes: [
                    .font: bottomFont,
                    .foregroundColor: ink.withAlphaComponent(0.95),
                    .paragraphStyle: paragraph,
                ]
            )

            let colX = dotRect.maxX + 3
            let colW = rect.width - colX - 3
            topAttr.draw(in: NSRect(x: colX, y: 10.5, width: colW, height: 10.5))
            bottomAttr.draw(in: NSRect(x: colX, y: 0.5, width: colW, height: 10.5))
            return true
        }
        return image
    }

    private static func drawArc(
        in rect: NSRect,
        startAngle: CGFloat,
        endAngle: CGFloat,
        lineWidth: CGFloat,
        lineCapStyle: NSBezierPath.LineCapStyle,
        color: NSColor
    ) {
        let path = NSBezierPath()
        path.appendArc(
            withCenter: NSPoint(x: rect.midX, y: rect.midY),
            radius: rect.width / 2,
            startAngle: startAngle,
            endAngle: endAngle,
            clockwise: true
        )
        path.lineWidth = lineWidth
        path.lineCapStyle = lineCapStyle
        color.setStroke()
        path.stroke()
    }
}
