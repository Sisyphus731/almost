import AppKit
import QuartzCore

// MARK: - Native AppKit Water-Droplet .clear Liquid Glass Surface Engine

/// Subclass of macOS 26/27 `NSGlassEffectView` engineered for crystal-clear water-droplet optical refraction:
/// - `style = .clear`
/// - `tintColor = nil` (never inject opaque pigment into the glass lens shader)
/// - `appearance = NSAppearance(named: .darkAqua)` + `set_adaptiveAppearance:(1)` so the glass never shifts
///   into a flat cloudy grey frost over dark windows.
/// - `hitTest(_:) -> nil` so mouse interaction passes cleanly to the sibling `NSHostingView`.
public final class AlmostNativeGlassView: NSGlassEffectView {
    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        configureWaterDropletGlass()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureWaterDropletGlass()
    }

    public func configureWaterDropletGlass(cornerRadius: CGFloat = 24) {
        self.style = .clear
        self.tintColor = nil
        self.cornerRadius = cornerRadius
        self.appearance = NSAppearance(named: .darkAqua)

        // Lock `_adaptiveAppearance` to `1` so `NSGlassEffectView` preserves water-droplet optical refraction
        // instead of auto-brightening into a flat milky frost over dark backgrounds.
        let adaptiveSel = NSSelectorFromString("set_adaptiveAppearance:")
        if self.responds(to: adaptiveSel),
           let methodIMP = self.method(for: adaptiveSel) {
            typealias SetAdaptiveAppearanceFn = @convention(c) (AnyObject, Selector, Int) -> Void
            let fn = unsafeBitCast(methodIMP, to: SetAdaptiveAppearanceFn.self)
            fn(self, adaptiveSel, 1)
        }
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// Lightweight `CAGradientLayer`-backed dark smoke scrim layered as a sibling above `AlmostNativeGlassView`
/// to provide crisp text legibility without polluting `NSGlassEffectView`'s backdrop optical refraction pass.
public final class AlmostGradientScrimView: NSView {
    public static let defaultAlphaStops: [CGFloat] = [0.46, 0.42, 0.40, 0.38]

    public let gradientLayer = CAGradientLayer()

    public var cornerRadius: CGFloat = 24 {
        didSet {
            updateGradientLayer()
        }
    }

    public var alphaStops: [CGFloat] = AlmostGradientScrimView.defaultAlphaStops {
        didSet {
            updateGradientLayer()
        }
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer?.addSublayer(gradientLayer)
        updateGradientLayer()
    }

    public override func layout() {
        super.layout()
        updateGradientLayer()
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateGradientLayer()
    }

    private func updateGradientLayer() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let rootLayer = layer, gradientLayer.superlayer !== rootLayer {
            rootLayer.addSublayer(gradientLayer)
        }
        gradientLayer.frame = bounds
        gradientLayer.cornerCurve = .continuous
        gradientLayer.cornerRadius = cornerRadius
        gradientLayer.masksToBounds = true
        gradientLayer.startPoint = CGPoint(x: 0.5, y: 1.0)
        gradientLayer.endPoint = CGPoint(x: 0.5, y: 0.0)
        gradientLayer.locations = [0.0, 0.34, 0.68, 1.0]
        let stops = alphaStops.count == 4 ? alphaStops : Self.defaultAlphaStops
        gradientLayer.colors = stops.map { NSColor.black.withAlphaComponent($0).cgColor }
        CATransaction.commit()
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

public final class AlmostLiquidGlassBackgroundView: NSView {
    public let glassView: AlmostNativeGlassView
    public let scrimView: AlmostGradientScrimView

    public var cornerRadius: CGFloat {
        didSet {
            glassView.cornerRadius = cornerRadius
            scrimView.cornerRadius = cornerRadius
        }
    }

    public init(
        frame frameRect: NSRect,
        cornerRadius: CGFloat = 24,
        scrimAlphaStops: [CGFloat] = AlmostGradientScrimView.defaultAlphaStops
    ) {
        self.cornerRadius = cornerRadius
        self.glassView = AlmostNativeGlassView(frame: CGRect(origin: .zero, size: frameRect.size))
        self.scrimView = AlmostGradientScrimView(frame: CGRect(origin: .zero, size: frameRect.size))
        super.init(frame: frameRect)

        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        appearance = NSAppearance(named: .darkAqua)

        glassView.configureWaterDropletGlass(cornerRadius: cornerRadius)
        glassView.autoresizingMask = [.width, .height]

        scrimView.cornerRadius = cornerRadius
        scrimView.alphaStops = scrimAlphaStops
        scrimView.autoresizingMask = [.width, .height]

        // Place `scrimView` as a sibling subview directly above `glassView` (never inside `glassView.contentView`,
        // which routes subviews through vibrancy compositing that washes out dark legibility scrims).
        addSubview(glassView)
        addSubview(scrimView, positioned: .above, relativeTo: glassView)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        glassView.frame = bounds
        scrimView.frame = bounds
    }

    public override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

/// Container `NSView` for floating Liquid Glass `NSPanel`s (`MenuBarFloatingPanel`, `DockPreviewPanel`,
/// `ScreenshotQuickPreviewFloatingPanel`).
/// Keeps `AlmostLiquidGlassBackgroundView` at subview index 0 and `hostingView` (`NSHostingView`) as a
/// sibling subview on top at index 1 so `NSHostingView`'s layer tree never interferes with
/// `NSGlassEffectView`'s backdrop optical refraction pass.
public final class AlmostLiquidGlassHostContainerView: NSView {
    public let glassBackgroundView: AlmostLiquidGlassBackgroundView
    public let hostingView: NSView

    public init(
        frame frameRect: NSRect,
        hostingView: NSView,
        cornerRadius: CGFloat = 24,
        scrimAlphaStops: [CGFloat] = [0.46, 0.42, 0.40, 0.38]
    ) {
        self.glassBackgroundView = AlmostLiquidGlassBackgroundView(
            frame: CGRect(origin: .zero, size: frameRect.size),
            cornerRadius: cornerRadius,
            scrimAlphaStops: scrimAlphaStops
        )
        self.hostingView = hostingView
        super.init(frame: frameRect)

        let darkAppearance = NSAppearance(named: .darkAqua)
        self.appearance = darkAppearance
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        glassBackgroundView.frame = bounds
        glassBackgroundView.autoresizingMask = [.width, .height]

        hostingView.appearance = darkAppearance
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor
        hostingView.frame = bounds
        hostingView.autoresizingMask = [.width, .height]

        addSubview(glassBackgroundView)
        addSubview(hostingView, positioned: .above, relativeTo: glassBackgroundView)
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func layout() {
        super.layout()
        glassBackgroundView.frame = bounds
        hostingView.frame = bounds
    }
}
