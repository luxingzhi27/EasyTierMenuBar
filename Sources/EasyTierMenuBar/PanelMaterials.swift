import AppKit
import QuartzCore
import SwiftUI

// MARK: - Window Backdrop Host (macOS 26+ Liquid Glass & Classic Popover Material)

/// Dedicated wash/sheen layer view placed strictly underneath the SwiftUI content
/// container so its CALayers can never obscure subviews during style/palette swaps.
@MainActor
private final class WashBackdropView: NSView {
    private let washLayer = CALayer()
    private let sheenLayer = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true

        washLayer.magnificationFilter = .linear
        washLayer.contentsGravity = .resizeAspectFill
        layer?.addSublayer(washLayer)

        sheenLayer.startPoint = CGPoint(x: 0, y: 1)
        sheenLayer.endPoint = CGPoint(x: 1, y: 0)
        layer?.addSublayer(sheenLayer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(palette: PanelPalette) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        let washOpacity = palette.washOpacity
        if washOpacity > 0.001, !reduceTransparency, let cgWash = PanelWashRenderer.washImage(for: palette) {
            washLayer.isHidden = false
            washLayer.contents = cgWash
            washLayer.opacity = Float(washOpacity)
        } else {
            washLayer.isHidden = true
            washLayer.contents = nil
        }

        let sheenColors = palette.windowSheenColors
        if sheenColors.isEmpty || reduceTransparency {
            sheenLayer.isHidden = true
        } else {
            sheenLayer.isHidden = false
            sheenLayer.colors = sheenColors.map { NSColor($0).cgColor }
        }

        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        washLayer.frame = bounds
        sheenLayer.frame = bounds
        CATransaction.commit()
    }
}

/// Non-interactive outline overlay view placed above the panel body to draw
/// crisp continuous corner borders without interfering with hit testing.
@MainActor
private final class OutlineOverlayView: NSView {
    private let outlineLayer = CAGradientLayer()
    private let outlineMaskLayer = CAShapeLayer()
    private var cornerRadius: CGFloat = 18

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        outlineLayer.startPoint = CGPoint(x: 0, y: 1)
        outlineLayer.endPoint = CGPoint(x: 1, y: 0)
        outlineMaskLayer.fillColor = NSColor.clear.cgColor
        outlineMaskLayer.strokeColor = NSColor.white.cgColor
        outlineLayer.mask = outlineMaskLayer
        layer?.addSublayer(outlineLayer)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(palette: PanelPalette, cornerRadius: CGFloat) {
        self.cornerRadius = cornerRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outlineLayer.colors = palette.windowOutlineColors.map { NSColor($0).cgColor }
        outlineMaskLayer.lineWidth = palette.style.usesLiquidGlassBackdrop ? 0.85 : 0.55
        CATransaction.commit()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        outlineLayer.frame = bounds
        outlineMaskLayer.frame = bounds
        outlineLayer.contentsScale = scale
        outlineMaskLayer.contentsScale = scale

        if bounds.width > 1, bounds.height > 1 {
            let lineWidth = outlineMaskLayer.lineWidth
            let insetRect = bounds.insetBy(dx: lineWidth / 2, dy: lineWidth / 2)
            let radius = min(
                max(0, cornerRadius - lineWidth / 2),
                min(insetRect.width, insetRect.height) / 2
            )
            outlineMaskLayer.path = CGPath(
                roundedRect: insetRect,
                cornerWidth: radius,
                cornerHeight: radius,
                transform: nil
            )
        } else {
            outlineMaskLayer.path = nil
        }
        CATransaction.commit()
    }
}

@MainActor
private final class GlassContentRootView: NSView {
    let washView: WashBackdropView
    let contentContainer: NSView

    init(washView: WashBackdropView, contentContainer: NSView) {
        self.washView = washView
        self.contentContainer = contentContainer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
        addSubview(washView)
        addSubview(contentContainer, positioned: .above, relativeTo: washView)
    }

    required init?(coder: NSCoder) {
        nil
    }

    override func layout() {
        super.layout()
        washView.frame = bounds
        contentContainer.frame = bounds
    }
}

/// Hosts the panel's outer window backdrop:
/// - On macOS 26+ in `liquidVivid` / `aura`, uses native `NSGlassEffectView`.
/// - On classic styles (`vibrant` / `balanced`) or macOS < 26, uses
///   `NSVisualEffectView(.popover, .behindWindow)`.
/// Keeps `washView` strictly beneath `contentContainer` as separate NSViews.
@MainActor
final class PanelBackdropHost: NSView {
    private let washView = WashBackdropView()
    private let contentContainer = NSView()
    private lazy var glassContentRoot = GlassContentRootView(
        washView: washView,
        contentContainer: contentContainer
    )
    private let outlineView = OutlineOverlayView()

    private var activeBackdrop: NSView?
    private var glassEffectView: NSView?
    private var visualEffectView: NSVisualEffectView?
    private var hostedContent: NSView?

    private var currentCornerRadius: CGFloat
    private var currentPalette: PanelPalette

    var isHostedContentAboveWash: Bool {
        let subviews = glassContentRoot.subviews
        guard let washIndex = subviews.firstIndex(of: washView),
              let contentIndex = subviews.firstIndex(of: contentContainer) else {
            return false
        }
        return contentIndex > washIndex && hostedContent?.superview === contentContainer
    }

    var currentContentBounds: CGRect {
        hostedContent?.frame ?? contentContainer.bounds
    }

    init(cornerRadius: CGFloat, palette: PanelPalette) {
        self.currentCornerRadius = cornerRadius
        self.currentPalette = palette
        super.init(frame: .zero)

        wantsLayer = true
        layer?.cornerRadius = cornerRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        glassContentRoot.translatesAutoresizingMaskIntoConstraints = true
        glassContentRoot.autoresizingMask = [.width, .height]
        glassContentRoot.layer?.cornerRadius = cornerRadius

        washView.translatesAutoresizingMaskIntoConstraints = true
        washView.autoresizingMask = [.width, .height]

        contentContainer.translatesAutoresizingMaskIntoConstraints = true
        contentContainer.autoresizingMask = [.width, .height]

        configureBackdrop(for: palette, cornerRadius: cornerRadius)

        outlineView.translatesAutoresizingMaskIntoConstraints = true
        outlineView.autoresizingMask = [.width, .height]
        addSubview(outlineView, positioned: .above, relativeTo: nil)
        outlineView.update(palette: palette, cornerRadius: cornerRadius)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func setContentView(_ view: NSView) {
        hostedContent?.removeFromSuperview()
        hostedContent = view
        view.translatesAutoresizingMaskIntoConstraints = false
        contentContainer.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
            view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
        ])
    }

    func update(palette: PanelPalette, cornerRadius: CGFloat) {
        let needsBackdropSwap = activeBackdrop == nil
            || currentPalette.style.usesLiquidGlassBackdrop != palette.style.usesLiquidGlassBackdrop

        currentPalette = palette
        currentCornerRadius = cornerRadius

        layer?.cornerRadius = cornerRadius
        glassContentRoot.layer?.cornerRadius = cornerRadius

        if needsBackdropSwap {
            configureBackdrop(for: palette, cornerRadius: cornerRadius)
        } else {
            applyBackdropProperties(for: palette, cornerRadius: cornerRadius)
        }

        washView.update(palette: palette)
        outlineView.update(palette: palette, cornerRadius: cornerRadius)
        synchronizeFrames()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private func configureBackdrop(for palette: PanelPalette, cornerRadius: CGFloat) {
        if #available(macOS 26.0, *), let prevGlass = activeBackdrop as? NSGlassEffectView {
            prevGlass.contentView = nil
        }
        glassContentRoot.removeFromSuperview()
        activeBackdrop?.removeFromSuperview()
        activeBackdrop = nil

        if #available(macOS 26.0, *), palette.style.usesLiquidGlassBackdrop {
            let glass = (glassEffectView as? NSGlassEffectView) ?? NSGlassEffectView()
            glassEffectView = glass
            glass.translatesAutoresizingMaskIntoConstraints = true
            glass.autoresizingMask = [.width, .height]
            glass.frame = bounds
            glass.style = .regular
            glass.cornerRadius = cornerRadius
            glass.tintColor = palette.windowGlassTintNSColor
            glassContentRoot.translatesAutoresizingMaskIntoConstraints = true
            glassContentRoot.autoresizingMask = [.width, .height]
            glassContentRoot.frame = bounds
            glass.contentView = glassContentRoot
            addSubview(glass, positioned: .below, relativeTo: outlineView)
            activeBackdrop = glass
        } else {
            let visual = visualEffectView ?? NSVisualEffectView()
            visualEffectView = visual
            visual.translatesAutoresizingMaskIntoConstraints = true
            visual.autoresizingMask = [.width, .height]
            visual.frame = bounds
            visual.material = .popover
            visual.blendingMode = .behindWindow
            visual.state = .active
            visual.wantsLayer = true
            visual.layer?.cornerRadius = cornerRadius
            visual.layer?.cornerCurve = .continuous
            visual.layer?.masksToBounds = true
            addSubview(visual, positioned: .below, relativeTo: outlineView)

            glassContentRoot.translatesAutoresizingMaskIntoConstraints = true
            glassContentRoot.autoresizingMask = [.width, .height]
            glassContentRoot.frame = visual.bounds
            visual.addSubview(glassContentRoot)
            activeBackdrop = visual
        }

        synchronizeFrames()
        washView.update(palette: palette)
    }

    private func applyBackdropProperties(for palette: PanelPalette, cornerRadius: CGFloat) {
        if #available(macOS 26.0, *), let glass = activeBackdrop as? NSGlassEffectView {
            glass.cornerRadius = cornerRadius
            glass.tintColor = palette.windowGlassTintNSColor
        } else if let visual = activeBackdrop as? NSVisualEffectView {
            visual.layer?.cornerRadius = cornerRadius
        }
    }

    private func synchronizeFrames() {
        activeBackdrop?.frame = bounds
        glassContentRoot.frame = bounds
        washView.frame = glassContentRoot.bounds
        contentContainer.frame = glassContentRoot.bounds
        outlineView.frame = bounds
    }

    override func layout() {
        super.layout()
        synchronizeFrames()
    }
}

// MARK: - Within-Window Card Material

struct PanelRowMaterial: NSViewRepresentable {
    var cornerRadius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .menu
        view.blendingMode = .withinWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = cornerRadius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.layer?.cornerRadius = cornerRadius
    }
}

struct ThemedCardModifier: ViewModifier {
    let palette: PanelPalette
    let module: PanelModuleKind
    var accentOverride: Color? = nil

    func body(content: Content) -> some View {
        let radius = palette.style.rowRadius
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let spec = palette.rowFadeTintStop(for: module, accentOverride: accentOverride)

        content
            .background {
                ZStack {
                    PanelRowMaterial(cornerRadius: radius)
                        .opacity(palette.style == .liquidVivid ? 0.56 : 0.90)

                    spec.baseFill

                    RowFadeOverlay(spec: spec)

                    if palette.cardBrightenOpacity > 0 {
                        Color.white.opacity(palette.cardBrightenOpacity)
                    }

                    if palette.style == .liquidVivid {
                        LinearGradient(
                            colors: [
                                Color.white.opacity(palette.isDark ? 0.10 : 0.36),
                                .clear,
                            ],
                            startPoint: .top,
                            endPoint: UnitPoint(x: 0.5, y: 0.32)
                        )
                    }
                }
                .clipShape(shape)
                .allowsHitTesting(false)
            }
            .clipShape(shape)
            .overlay {
                if let borderColors = palette.cardBorderGradientColors(for: module, accentOverride: accentOverride) {
                    shape
                        .strokeBorder(
                            LinearGradient(
                                colors: borderColors,
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            lineWidth: palette.style == .liquidVivid ? 0.75 : 0.55
                        )
                        .allowsHitTesting(false)
                } else {
                    shape
                        .strokeBorder(palette.cardBorderColor, lineWidth: 0.5)
                        .allowsHitTesting(false)
                }
            }
    }
}

private struct RowFadeOverlay: View {
    let spec: RowColorSpec

    var body: some View {
        GeometryReader { proxy in
            if spec.isHorizontal {
                LinearGradient(
                    stops: [
                        .init(color: spec.gradientTop, location: 0),
                        .init(color: spec.gradientTop.opacity(0.32), location: 0.28),
                        .init(color: .clear, location: 0.62),
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            } else {
                let height = max(proxy.size.height, 1)
                let plateau: CGFloat = 40
                LinearGradient(
                    stops: [
                        .init(color: spec.gradientTop, location: 0),
                        .init(color: spec.gradientTop, location: min(plateau / height, 1)),
                        .init(color: spec.gradientBottom, location: min(spec.fadeDistance / height, 1)),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
    }
}

extension View {
    func themedCard(
        palette: PanelPalette,
        module: PanelModuleKind,
        accentOverride: Color? = nil
    ) -> some View {
        modifier(ThemedCardModifier(palette: palette, module: module, accentOverride: accentOverride))
    }
}

// MARK: - Synchronized Multi-Section Disclosure Motion

enum PanelDisclosure: Hashable, Sendable {
    case service
    case nodes
    case topology
}

struct PanelDisclosurePresentation: Equatable {
    var serviceHeight: CGFloat = 0
    var nodesHeight: CGFloat = 94.5
    var topologyHeight: CGFloat = 0
}

@MainActor
final class PanelDisclosureMotion: ObservableObject {
    @Published private(set) var presentation = PanelDisclosurePresentation()

    private struct SectionTrack {
        var start: CGFloat
        var target: CGFloat
    }

    private var tracks: [PanelDisclosure: SectionTrack] = [:]
    private(set) var isAnimating = false

    func height(for section: PanelDisclosure) -> CGFloat {
        switch section {
        case .service: return presentation.serviceHeight
        case .nodes: return presentation.nodesHeight
        case .topology: return presentation.topologyHeight
        }
    }

    func synchronize(_ section: PanelDisclosure, to height: CGFloat) {
        if isAnimating {
            tracks[section] = SectionTrack(start: self.height(for: section), target: max(0, height))
            return
        }
        setHeight(height, for: section)
    }

    func beginTransitions(_ updates: [PanelDisclosure: CGFloat]) {
        for section in [PanelDisclosure.service, .nodes, .topology] {
            let current = height(for: section)
            let target = updates[section] ?? tracks[section]?.target ?? current
            tracks[section] = SectionTrack(start: current, target: max(0, target))
        }
        isAnimating = true
    }

    func apply(progress: CGFloat) {
        guard isAnimating else { return }
        let clamped = min(1, max(0, progress))
        var next = presentation
        if let track = tracks[.service] {
            next.serviceHeight = max(0, track.start + (track.target - track.start) * clamped)
        }
        if let track = tracks[.nodes] {
            next.nodesHeight = max(0, track.start + (track.target - track.start) * clamped)
        }
        if let track = tracks[.topology] {
            next.topologyHeight = max(0, track.start + (track.target - track.start) * clamped)
        }
        if next != presentation {
            presentation = next
        }
    }

    func finish() {
        guard isAnimating else { return }
        var next = presentation
        if let track = tracks[.service] { next.serviceHeight = track.target }
        if let track = tracks[.nodes] { next.nodesHeight = track.target }
        if let track = tracks[.topology] { next.topologyHeight = track.target }
        presentation = next
        tracks.removeAll()
        isAnimating = false
    }

    private func setHeight(_ height: CGFloat, for section: PanelDisclosure) {
        var next = presentation
        switch section {
        case .service: next.serviceHeight = max(0, height)
        case .nodes: next.nodesHeight = max(0, height)
        case .topology: next.topologyHeight = max(0, height)
        }
        guard next != presentation else { return }
        presentation = next
    }
}

// MARK: - Top-Pinned Layouts & Reveal Viewport

struct TopPinnedColumnLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        let width = proposal.width ?? subviews.map {
            $0.sizeThatFits(.unspecified).width
        }.max() ?? 0
        let sizes = subviews.map {
            $0.sizeThatFits(ProposedViewSize(width: width, height: nil))
        }
        return CGSize(
            width: width,
            height: sizes.map(\.height).reduce(0, +)
                + CGFloat(max(0, sizes.count - 1)) * spacing
        )
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        var y = bounds.minY
        for subview in subviews {
            let size = subview.sizeThatFits(ProposedViewSize(width: bounds.width, height: nil))
            subview.place(
                at: CGPoint(x: bounds.minX, y: y),
                anchor: .topLeading,
                proposal: ProposedViewSize(width: bounds.width, height: size.height)
            )
            y += size.height + spacing
        }
    }

    func explicitAlignment(
        of guide: VerticalAlignment,
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGFloat? { nil }
}

struct RevealViewportLayout: Layout {
    let height: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) -> CGSize {
        CGSize(width: proposal.width ?? 0, height: max(0, height))
    }

    func placeSubviews(
        in bounds: CGRect,
        proposal: ProposedViewSize,
        subviews: Subviews,
        cache: inout ()
    ) {
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: nil)
        )
    }
}

// MARK: - DisplayLink & Fallback Panel Height Animators

@MainActor
protocol PanelHeightAnimating: AnyObject {
    var isAnimating: Bool { get }
    func animate(
        from startHeight: CGFloat,
        to targetHeight: CGFloat,
        onFrame: @escaping (CGFloat, CGFloat) -> Void,
        onSettle: (() -> Void)?
    )
    func cancel()
}

@available(macOS 14.0, *)
@MainActor
final class DisplayLinkPanelHeightAnimator: NSObject, PanelHeightAnimating {
    private let screen: () -> NSScreen?
    private var displayLink: CADisplayLink?
    private var startHeight: CGFloat = 0
    private var targetHeight: CGFloat = 0
    private var startTime: CFTimeInterval = 0
    private var onFrame: ((CGFloat, CGFloat) -> Void)?
    private var completion: (() -> Void)?

    private let response = 0.28
    private lazy var omega = 2 * Double.pi / response

    private(set) var isAnimating = false

    init(screen: @escaping () -> NSScreen?) {
        self.screen = screen
    }

    deinit {
        displayLink?.invalidate()
    }

    func animate(
        from startHeight: CGFloat,
        to targetHeight: CGFloat,
        onFrame: @escaping (CGFloat, CGFloat) -> Void,
        onSettle: (() -> Void)?
    ) {
        self.startHeight = startHeight
        self.targetHeight = targetHeight
        self.startTime = CACurrentMediaTime()
        self.onFrame = onFrame
        self.completion = onSettle
        self.isAnimating = true

        if displayLink == nil, let screen = screen() ?? NSScreen.main {
            let link = screen.displayLink(target: self, selector: #selector(step(_:)))
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else if displayLink == nil {
            finish()
        }
    }

    func cancel() {
        isAnimating = false
        displayLink?.invalidate()
        displayLink = nil
        onFrame = nil
        completion = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        let elapsed = link.targetTimestamp - startTime
        guard elapsed > 0 else { return }

        // Single normalized damped spring drives both the outer NSPanel frame and
        // inner disclosure reveal heights identically so they never drift apart.
        let p = scalarPosition(at: elapsed, from: 0.0, to: 1.0, v0: 0.0)
        let pv = scalarVelocity(at: elapsed, from: 0.0, to: 1.0, v0: 0.0)
        let clamped = CGFloat(min(1.0, max(0.0, p)))
        let frameHeight = startHeight + (targetHeight - startHeight) * clamped

        if (abs(p - 1.0) < 0.002 && abs(pv) < 0.02) || elapsed > 1.6 {
            finish()
        } else {
            onFrame?(frameHeight, clamped)
        }
    }

    private func finish() {
        isAnimating = false
        displayLink?.invalidate()
        displayLink = nil
        onFrame?(targetHeight, 1.0)
        onFrame = nil
        let action = completion
        completion = nil
        action?()
    }

    private func scalarPosition(at elapsed: CFTimeInterval, from x0: Double, to xt: Double, v0: Double) -> Double {
        let displacement = x0 - xt
        let linear = v0 + omega * displacement
        return xt + exp(-omega * elapsed) * (displacement + linear * elapsed)
    }

    private func scalarVelocity(at elapsed: CFTimeInterval, from x0: Double, to xt: Double, v0: Double) -> Double {
        let displacement = x0 - xt
        let linear = v0 + omega * displacement
        let wave = displacement + linear * elapsed
        return exp(-omega * elapsed) * (linear - omega * wave)
    }
}

@MainActor
final class TimerPanelHeightAnimator: PanelHeightAnimating {
    private var timer: Timer?
    private var start: CGFloat = 0
    private var targetHeight: CGFloat = 0
    private var startTime: CFTimeInterval = 0
    private var onFrame: ((CGFloat, CGFloat) -> Void)?
    private var completion: (() -> Void)?

    private(set) var isAnimating = false

    func animate(
        from startHeight: CGFloat,
        to targetHeight: CGFloat,
        onFrame: @escaping (CGFloat, CGFloat) -> Void,
        onSettle: (() -> Void)?
    ) {
        cancel()
        self.start = startHeight
        self.targetHeight = targetHeight
        self.startTime = CACurrentMediaTime()
        self.onFrame = onFrame
        self.completion = onSettle
        self.isAnimating = true

        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func cancel() {
        isAnimating = false
        timer?.invalidate()
        timer = nil
        onFrame = nil
        completion = nil
    }

    private func step() {
        let progress = min(1, (CACurrentMediaTime() - startTime) / 0.28)
        let eased = 1 - pow(1 - progress, 3)
        let height = start + (targetHeight - start) * eased
        onFrame?(height, CGFloat(eased))
        guard progress >= 1 else { return }

        isAnimating = false
        timer?.invalidate()
        timer = nil
        onFrame = nil
        let action = completion
        completion = nil
        action?()
    }
}
