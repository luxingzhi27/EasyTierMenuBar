import AppKit
import SwiftUI

enum PanelModuleKind: String, CaseIterable, Identifiable, Sendable {
    case service
    case nodes
    case topology

    var id: String { rawValue }
}

struct PanelPalette: Equatable, Sendable {
    let colorScheme: ColorScheme
    let style: PanelVisualStyle
    let preset: ColorPalettePreset
    let intensity: ColorIntensity

    init(
        colorScheme: ColorScheme,
        style: PanelVisualStyle = .liquidVivid,
        preset: ColorPalettePreset = .waterLilies,
        intensity: ColorIntensity = .vivid
    ) {
        self.colorScheme = colorScheme
        self.style = style
        self.preset = preset
        self.intensity = intensity
    }

    var isDark: Bool { colorScheme == .dark }

    private var isWarmPreset: Bool {
        preset == .haystacks || preset == .poppyField || preset == .rouenCathedral
    }

    // MARK: - Typography Hierarchy

    var primaryText: Color {
        switch style {
        case .liquidVivid, .aura:
            if isWarmPreset {
                return isDark ? Color(hex: 0xF7F3EE) : Color(hex: 0x261E19)
            }
            return isDark ? Color(hex: 0xF3F5F9) : Color(hex: 0x191E29)
        case .vibrant:
            return isDark ? Color.white.opacity(0.95) : Color(hex: 0x1D2028)
        case .balanced:
            return isDark ? Color(hex: 0xEFEFF4) : Color(hex: 0x1E2330)
        }
    }

    var valueText: Color {
        switch style {
        case .liquidVivid, .aura:
            if isWarmPreset {
                return isDark ? Color(hex: 0xFCF9F5) : Color(hex: 0x1F1814)
            }
            return isDark ? Color(hex: 0xFAFBFE) : Color(hex: 0x141924)
        case .vibrant:
            return isDark ? Color.white.opacity(0.92) : Color(hex: 0x222733)
        case .balanced:
            return isDark ? Color(hex: 0xF2F3F8) : Color(hex: 0x262D3D)
        }
    }

    var secondaryText: Color {
        switch style {
        case .liquidVivid, .aura:
            if isWarmPreset {
                return isDark ? Color(hex: 0xDFD5CA) : Color(hex: 0x57493E)
            }
            return isDark ? Color(hex: 0xCDD3E5) : Color(hex: 0x40485D)
        case .vibrant:
            return isDark ? Color.white.opacity(0.82) : Color(hex: 0x39404E)
        case .balanced:
            return isDark ? Color(hex: 0xC6CBD9) : Color(hex: 0x464F62)
        }
    }

    var captionText: Color {
        switch style {
        case .liquidVivid, .aura:
            if isWarmPreset {
                return isDark ? Color(hex: 0xB8ABA0) : Color(hex: 0x736357)
            }
            return isDark ? Color(hex: 0xA3ABC2) : Color(hex: 0x5B6378)
        case .vibrant:
            return isDark ? Color.white.opacity(0.72) : Color(hex: 0x505766)
        case .balanced:
            return isDark ? Color(hex: 0x9AA2B8) : Color(hex: 0x5E677A)
        }
    }

    // MARK: - Surfaces & Borders

    var trackFill: Color {
        switch style {
        case .liquidVivid:
            if isWarmPreset {
                return isDark ? Color(hex: 0xFFF3E4).opacity(0.068) : Color(hex: 0x4A321F).opacity(0.05)
            }
            return isDark ? Color.white.opacity(0.064) : Color.black.opacity(0.044)
        case .aura:
            return isDark ? Color.white.opacity(0.055) : Color.black.opacity(0.042)
        case .vibrant, .balanced:
            return isDark ? Color.white.opacity(0.045) : Color.black.opacity(0.042)
        }
    }

    var rowGrooveFill: Color {
        switch style {
        case .liquidVivid:
            if isWarmPreset {
                return isDark ? Color(hex: 0xFFF3E4).opacity(0.09) : Color(hex: 0x4A321F).opacity(0.062)
            }
            return isDark ? Color.white.opacity(0.084) : Color.black.opacity(0.056)
        case .aura, .vibrant, .balanced:
            return isDark ? Color.white.opacity(0.060) : Color.black.opacity(0.052)
        }
    }

    var cardFill: Color {
        switch style {
        case .liquidVivid:
            if isWarmPreset {
                return isDark ? Color(hex: 0x201814).opacity(0.38) : Color(hex: 0xFFFBF5).opacity(0.50)
            }
            return isDark ? Color(hex: 0x131722).opacity(0.36) : Color.white.opacity(0.48)
        case .aura:
            return isDark ? Color.white.opacity(0.05) : Color.white.opacity(0.48)
        case .vibrant:
            return isDark ? Color.black.opacity(0.27) : Color.white.opacity(0.58)
        case .balanced:
            return isDark ? Color.black.opacity(0.22) : Color.white.opacity(0.24)
        }
    }

    var cardBrightenOpacity: Double {
        switch style {
        case .liquidVivid:
            return isDark ? 0.015 : 0.10
        case .aura:
            return 0
        case .vibrant:
            return isDark ? 0.01 : 0.08
        case .balanced:
            return isDark ? 0.01 : 0.06
        }
    }

    var cardBorderColor: Color {
        switch style {
        case .liquidVivid:
            return isDark ? Color.white.opacity(0.14) : Color.white.opacity(0.74)
        case .aura:
            return isDark ? Color.white.opacity(0.16) : Color.white.opacity(0.68)
        case .vibrant, .balanced:
            return isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
        }
    }

    func cardBorderGradientColors(for module: PanelModuleKind?, accentOverride: Color? = nil) -> [Color]? {
        guard style == .liquidVivid || style == .aura else { return nil }
        let tint = accentOverride ?? module.map { moduleTint(for: $0) } ?? accentPrimary
        let edgeBoost = min(0.40, 0.25 * intensity.fillMultiplier)
        if style == .liquidVivid {
            return isDark
                ? [tint.opacity(edgeBoost), Color.white.opacity(0.15), tint.opacity(edgeBoost * 0.45)]
                : [Color.white.opacity(0.88), tint.opacity(edgeBoost * 0.55), Color.white.opacity(0.55)]
        }
        return isDark
            ? [tint.opacity(0.18 * intensity.fillMultiplier), Color.white.opacity(0.08)]
            : [Color.white.opacity(0.82), Color.black.opacity(0.055)]
    }

    var windowOutlineColors: [Color] {
        switch style {
        case .liquidVivid:
            return isDark
                ? [accentPrimary.opacity(0.30), Color.white.opacity(0.18), accentSecondary.opacity(0.24)]
                : [Color.white.opacity(0.92), accentPrimary.opacity(0.20), Color.white.opacity(0.58)]
        case .aura:
            return isDark
                ? [Color.white.opacity(0.22), Color.white.opacity(0.08)]
                : [Color.white.opacity(0.88), Color.white.opacity(0.40)]
        case .vibrant, .balanced:
            return isDark
                ? [Color.white.opacity(0.18), Color.white.opacity(0.08)]
                : [Color.black.opacity(0.15), Color.black.opacity(0.08)]
        }
    }

    var windowSheenColors: [Color] {
        switch style {
        case .liquidVivid:
            return [
                Color.white.opacity(isDark ? 0.085 : 0.34),
                accentPrimary.opacity(isDark ? 0.03 : 0.045),
                isDark ? accentSecondary.opacity(0.05) : Color.white.opacity(0.10),
            ]
        case .aura:
            return [
                Color.white.opacity(isDark ? 0.07 : 0.30),
                .clear,
                isDark ? accentSecondary.opacity(0.04) : Color.white.opacity(0.10),
            ]
        case .vibrant, .balanced:
            return []
        }
    }

    var windowGlassTintNSColor: NSColor {
        let base = NSColor(accentPrimary)
        let alpha: CGFloat = switch style {
        case .liquidVivid:
            isDark
                ? CGFloat(min(0.16, 0.095 * intensity.washMultiplier))
                : CGFloat(min(0.12, 0.075 * intensity.washMultiplier))
        case .aura:
            isDark ? 0.065 : 0.045
        case .vibrant, .balanced:
            0.015
        }
        return base.withAlphaComponent(alpha)
    }

    var washOpacity: Double {
        let mult = intensity.washMultiplier
        switch style {
        case .liquidVivid:
            return min(0.62, (isDark ? 0.42 : 0.44) * mult)
        case .aura:
            return min(0.52, (isDark ? 0.34 : 0.36) * mult)
        case .vibrant:
            return min(0.32, (isDark ? 0.16 : 0.18) * mult)
        case .balanced:
            return 0
        }
    }

    // MARK: - Distinct Warm & Cool Monet Palette Tokens

    var accentPrimary: Color { moduleTint(for: .nodes) }
    var accentSecondary: Color { moduleTint(for: .topology) }

    var previewSwatches: [Color] {
        [moduleTint(for: .service), moduleTint(for: .nodes), moduleTint(for: .topology)]
    }

    func moduleTint(for module: PanelModuleKind) -> Color {
        switch (preset, module) {
        // 1. 睡莲池畔（冷调水蓝与紫）
        case (.waterLilies, .service):
            return Color(hex: isDark ? 0x62C4B4 : 0x227D70)
        case (.waterLilies, .nodes):
            return Color(hex: isDark ? 0x72ACE3 : 0x2E6BB0)
        case (.waterLilies, .topology):
            return Color(hex: isDark ? 0xB497DB : 0x7654A8)

        // 2. 干草垛（暖金琥珀与陶土）
        case (.haystacks, .service):
            return Color(hex: isDark ? 0xA2C96B : 0x5B7D2F)
        case (.haystacks, .nodes):
            return Color(hex: isDark ? 0xEDAE55 : 0xBF7619)
        case (.haystacks, .topology):
            return Color(hex: isDark ? 0xE6886E : 0xB85237)

        // 3. 罂粟花田（明媚暖珊瑚玫瑰与落霞橘）
        case (.poppyField, .service):
            return Color(hex: isDark ? 0x78CCA5 : 0x327F5E)
        case (.poppyField, .nodes):
            return Color(hex: isDark ? 0xED8290 : 0xC44757)
        case (.poppyField, .topology):
            return Color(hex: isDark ? 0xF0A370 : 0xC7692D)

        // 4. 卢昂日光（温润香槟暖金与暮玫瑰）
        case (.rouenCathedral, .service):
            return Color(hex: isDark ? 0x99C287 : 0x537A45)
        case (.rouenCathedral, .nodes):
            return Color(hex: isDark ? 0xE0B46E : 0xAE792E)
        case (.rouenCathedral, .topology):
            return Color(hex: isDark ? 0xCC91A9 : 0x91536B)

        // 5. 吉维尼春园（清新森系嫩绿与紫藤）
        case (.givernyMorning, .service):
            return Color(hex: isDark ? 0x70CF98 : 0x2B8252)
        case (.givernyMorning, .nodes):
            return Color(hex: isDark ? 0x62C9BC : 0x1D8074)
        case (.givernyMorning, .topology):
            return Color(hex: isDark ? 0xB098E3 : 0x7056A6)
        }
    }

    func severityTint(for severity: MonitorSeverity) -> Color {
        switch preset {
        case .waterLilies:
            switch severity {
            case .neutral: return captionText
            case .calm: return Color(hex: isDark ? 0x64C7B0 : 0x237E69)
            case .warning: return Color(hex: isDark ? 0xE0AE6E : 0xB57932)
            case .critical: return Color(hex: isDark ? 0xE07E90 : 0xB8465B)
            }
        case .haystacks:
            switch severity {
            case .neutral: return captionText
            case .calm: return Color(hex: isDark ? 0x9ECA6E : 0x598031)
            case .warning: return Color(hex: isDark ? 0xF0AF54 : 0xBF7418)
            case .critical: return Color(hex: isDark ? 0xE87A72 : 0xBA423B)
            }
        case .poppyField:
            switch severity {
            case .neutral: return captionText
            case .calm: return Color(hex: isDark ? 0x78CCA5 : 0x327F5E)
            case .warning: return Color(hex: isDark ? 0xF0A370 : 0xC7692D)
            case .critical: return Color(hex: isDark ? 0xEB7584 : 0xBD3E4E)
            }
        case .rouenCathedral:
            switch severity {
            case .neutral: return captionText
            case .calm: return Color(hex: isDark ? 0x8FC295 : 0x4A7A52)
            case .warning: return Color(hex: isDark ? 0xE0B46E : 0xAE792E)
            case .critical: return Color(hex: isDark ? 0xDB848A : 0xAE4D54)
            }
        case .givernyMorning:
            switch severity {
            case .neutral: return captionText
            case .calm: return Color(hex: isDark ? 0x70CF98 : 0x2B8252)
            case .warning: return Color(hex: isDark ? 0xE5B567 : 0xB87E2A)
            case .critical: return Color(hex: isDark ? 0xE37E88 : 0xB84954)
            }
        }
    }

    var directTint: Color { severityTint(for: .calm) }
    var relayTint: Color { severityTint(for: .warning) }
    var dangerTint: Color { severityTint(for: .critical) }

    func latencyTint(for ms: Double?) -> Color {
        guard let ms else { return captionText }
        if ms < 40 { return directTint }
        if ms < 110 { return relayTint }
        return dangerTint
    }

    func rowSeparator(for module: PanelModuleKind, accentOverride: Color? = nil) -> Color {
        let tint = accentOverride ?? moduleTint(for: module)
        switch style {
        case .liquidVivid:
            return tint.opacity(isDark ? 0.24 : 0.16)
        case .aura:
            return isDark ? Color.white.opacity(0.10) : tint.opacity(0.14)
        case .vibrant:
            return tint.opacity(isDark ? 0.22 : 0.12)
        case .balanced:
            return isDark ? Color(hex: 0x7A91B4).opacity(0.20) : Color.black.opacity(0.08)
        }
    }

    func rowFadeTintStop(for module: PanelModuleKind, accentOverride: Color? = nil) -> RowColorSpec {
        let tint = accentOverride ?? moduleTint(for: module)
        let m = intensity.fillMultiplier

        switch style {
        case .liquidVivid:
            return RowColorSpec(
                baseFill: cardFill,
                gradientTop: tint.opacity(min(0.26, (isDark ? 0.16 : 0.10) * m)),
                gradientBottom: tint.opacity(min(0.06, (isDark ? 0.025 : 0.015) * m)),
                fadeDistance: 135
            )
        case .vibrant:
            return RowColorSpec(
                baseFill: cardFill,
                gradientTop: tint.opacity(min(0.22, (isDark ? 0.15 : 0.08) * m)),
                gradientBottom: tint.opacity(isDark ? 0.015 : 0.0),
                fadeDistance: 118
            )
        case .aura:
            return RowColorSpec(
                baseFill: cardFill,
                gradientTop: tint.opacity(min(0.18, (isDark ? 0.12 : 0.065) * m)),
                gradientBottom: .clear,
                fadeDistance: 120,
                isHorizontal: true
            )
        case .balanced:
            return RowColorSpec(
                baseFill: cardFill,
                gradientTop: .clear,
                gradientBottom: .clear,
                fadeDistance: 100
            )
        }
    }

    // MARK: - Distinct Atmospheric Wash Meshes (5x6 Bilinear Grid)

    var washGridHex: [UInt32] {
        switch (preset, isDark) {
        // 1. 睡莲池畔（冷调池蓝与紫）
        case (.waterLilies, true):
            return [
                0x192530, 0x1B2B3A, 0x212940, 0x28233C, 0x1E2635,
                0x182931, 0x1C2E3E, 0x232B44, 0x2B2440, 0x1F2838,
                0x192C34, 0x1D3041, 0x252C46, 0x2C2542, 0x202A3A,
                0x1A2832, 0x1E2C3E, 0x252A43, 0x2A233E, 0x202737,
                0x19242E, 0x1D2839, 0x23273E, 0x282239, 0x1E2333,
                0x18212A, 0x1B2534, 0x212438, 0x252035, 0x1C212F,
            ]
        case (.waterLilies, false):
            return [
                0xE2F0F4, 0xDFEBF6, 0xE8E8F6, 0xF0E6F3, 0xE7EFF4,
                0xDFF1F0, 0xDDEAF6, 0xE6E7F7, 0xEFE5F3, 0xE5EEF4,
                0xE0F1EF, 0xDEEAF5, 0xE7E6F6, 0xF0E5F2, 0xE6EEF4,
                0xE5EFF0, 0xE4EAF4, 0xEBE8F5, 0xF1E8F2, 0xE9EDF3,
                0xE9EEF1, 0xE8ECF4, 0xEDEAF4, 0xF2EBF1, 0xEBECF3,
                0xEBF0F2, 0xEAEDF3, 0xEEECF4, 0xF2ECF2, 0xEDEFF3,
            ]

        // 2. 干草垛（显著暖金琥珀 × 焦糖陶土）
        case (.haystacks, true):
            return [
                0x2D2218, 0x352518, 0x3B251B, 0x38221D, 0x2B2119,
                0x302418, 0x392819, 0x40281D, 0x3C241E, 0x2F231A,
                0x322619, 0x3C2A1A, 0x432A1E, 0x3E2520, 0x31241B,
                0x2F2418, 0x38271A, 0x3E271E, 0x3A231F, 0x2E221A,
                0x2B2117, 0x332419, 0x38241C, 0x34211D, 0x2A2019,
                0x271E16, 0x2E2118, 0x32211B, 0x2F1F1B, 0x261D17,
            ]
        case (.haystacks, false):
            return [
                0xFBF2DE, 0xFAECD2, 0xF9E6CD, 0xF7E1CE, 0xF7ECDC,
                0xFCF1DA, 0xFBE9CD, 0xFAE3C8, 0xF8DFCA, 0xF7EAD9,
                0xFCF0D8, 0xFBE8CB, 0xFAE1C6, 0xF8DDC8, 0xF7E9D7,
                0xFAF0DC, 0xFAEAD1, 0xF8E4CC, 0xF7E0CD, 0xF6EAD9,
                0xF8F0E1, 0xF8ECE7, 0xF7E7D5, 0xF6E4D5, 0xF5ECDF,
                0xF6EFE4, 0xF6EDE0, 0xF6E9DB, 0xF5E7DB, 0xF5EDE3,
            ]

        // 3. 罂粟花田（明媚暖玫瑰珊瑚 × 落霞杏橘）
        case (.poppyField, true):
            return [
                0x311E26, 0x3A2029, 0x3E2424, 0x38241E, 0x2D1F25,
                0x341F28, 0x3F212B, 0x442625, 0x3D261F, 0x302127,
                0x362029, 0x42222C, 0x472826, 0x3F2820, 0x312228,
                0x331F27, 0x3D212A, 0x422625, 0x3B2620, 0x2F2026,
                0x2E1D24, 0x371F27, 0x3B2323, 0x35231E, 0x2B1E23,
                0x291B21, 0x311D24, 0x342021, 0x30201D, 0x271B20,
            ]
        case (.poppyField, false):
            return [
                0xFCE7EB, 0xFDE2E3, 0xFDE5D9, 0xFCEAD6, 0xF9E8EC,
                0xFDE4E9, 0xFEE0E0, 0xFDE3D5, 0xFCE8D2, 0xF9E6EA,
                0xFDE2E7, 0xFEDEDF, 0xFDE1D3, 0xFCE6D0, 0xF8E4E8,
                0xFCE5EA, 0xFCE2E3, 0xFCE4D9, 0xFBE9D7, 0xF7E7EB,
                0xFAE9EE, 0xFAE7E7, 0xFAE8DF, 0xFAECDE, 0xF7EAEF,
                0xF8ECEF, 0xF9EAEB, 0xF9EBE4, 0xF8EEE3, 0xF6ECF0,
            ]

        // 4. 卢昂日光（温润香槟米金 × 暮光玫瑰褐）
        case (.rouenCathedral, true):
            return [
                0x2A241E, 0x302620, 0x322526, 0x2F2329, 0x282222,
                0x2D261F, 0x342821, 0x362728, 0x32252B, 0x2A2424,
                0x2F2720, 0x362A22, 0x382829, 0x34262D, 0x2C2526,
                0x2C251F, 0x322721, 0x342628, 0x30242B, 0x292324,
                0x28221D, 0x2D241F, 0x2F2425, 0x2C2227, 0x262121,
                0x251F1B, 0x29211D, 0x2B2122, 0x281F24, 0x231E1F,
            ]
        case (.rouenCathedral, false):
            return [
                0xF8EFE0, 0xF7EADC, 0xF4E7DF, 0xF2E5E4, 0xF4ECE2,
                0xF9EEDC, 0xF8E8D8, 0xF5E5DC, 0xF3E3E2, 0xF4EAE0,
                0xF9EDDB, 0xF8E7D7, 0xF6E4DB, 0xF4E2E1, 0xF4E9DF,
                0xF7EEDF, 0xF6EADC, 0xF4E6DF, 0xF2E5E4, 0xF4ECE3,
                0xF5EFE3, 0xF5ECE0, 0xF3E9E3, 0xF2E8E7, 0xF3EDE7,
                0xF4EFE6, 0xF3EDE4, 0xF2EBE6, 0xF1EAE9, 0xF2EEE9,
            ]

        // 5. 吉维尼春园（清新森系嫩绿 × 薄荷青 × 淡紫藤）
        case (.givernyMorning, true):
            return [
                0x1A2A21, 0x1B2E29, 0x1F2C33, 0x262638, 0x1C2827,
                0x1A2E23, 0x1B322C, 0x202F37, 0x28273C, 0x1D2B2A,
                0x1B3025, 0x1C342E, 0x223039, 0x29283E, 0x1E2C2C,
                0x1B2C23, 0x1C302B, 0x212D36, 0x27263A, 0x1D2929,
                0x1A2720, 0x1B2B27, 0x1F2932, 0x242435, 0x1C2526,
                0x18231D, 0x1A2724, 0x1D252E, 0x212231, 0x1A2223,
            ]
        case (.givernyMorning, false):
            return [
                0xE8F6E8, 0xE2F4EA, 0xE3F0F2, 0xECE9F5, 0xEBF3EC,
                0xE5F7E5, 0xDFF4E8, 0xE0EFF2, 0xEBE8F6, 0xE9F3EA,
                0xE5F6E6, 0xE0F3E8, 0xE2EEF1, 0xECE8F5, 0xE9F2EB,
                0xE9F4EA, 0xE5F1EB, 0xE6EEF1, 0xEEEAF4, 0xECF2ED,
                0xEDF3ED, 0xE9F1ED, 0xEAEFF1, 0xEFECE4, 0xEEF2EF,
                0xEEF3EE, 0xEBF1EE, 0xECEFF1, 0xF0EEF3, 0xEFF2F0,
            ]
        }
    }
}

struct RowColorSpec: Equatable, Sendable {
    let baseFill: Color
    let gradientTop: Color
    let gradientBottom: Color
    let fadeDistance: CGFloat
    var isHorizontal: Bool = false
}

/// Bilinearly interpolated 5x6 atmospheric wash mesh renderer.
@MainActor
enum PanelWashRenderer {
    private struct CacheKey: Hashable {
        let preset: ColorPalettePreset
        let isDark: Bool
    }

    private static var cache: [CacheKey: CGImage] = [:]

    static func washImage(for palette: PanelPalette) -> CGImage? {
        let key = CacheKey(preset: palette.preset, isDark: palette.isDark)
        if let cached = cache[key] { return cached }
        guard let image = buildImage(grid: palette.washGridHex) else { return nil }
        cache[key] = image
        return image
    }

    private static func buildImage(grid: [UInt32]) -> CGImage? {
        guard grid.count == 30 else { return nil }
        let width = 44
        let height = 56
        var rgba = [UInt8](repeating: 255, count: width * height * 4)

        for y in 0..<height {
            let v = Double(y) * 5.0 / Double(height)
            let j = min(4, Int(v))
            let ty = v - Double(j)
            for x in 0..<width {
                let u = Double(x) * 4.0 / Double(width)
                let i = min(3, Int(u))
                let tx = u - Double(i)
                for channel in 0...2 {
                    func sample(_ a: Int, _ b: Int) -> Double {
                        Double((grid[b * 5 + a] >> ((2 - channel) * 8)) & 255)
                    }
                    let top = sample(i, j) * (1 - tx) + sample(i + 1, j) * tx
                    let bottom = sample(i, j + 1) * (1 - tx) + sample(i + 1, j + 1) * tx
                    let value = (top * (1 - ty) + bottom * ty).rounded()
                    rgba[(y * width + x) * 4 + channel] = UInt8(max(0, min(255, value)))
                }
            }
        }

        guard let source = CGDataProvider(data: Data(rgba) as CFData),
              let rgb = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: rgb,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: source,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0
        )
    }
}
