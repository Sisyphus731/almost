import SwiftUI

// MARK: - Apple Liquid Glass × Fluid Light Animated Backdrop & Rim Modifiers (For Dock Preview & Theme Workshop)

/// Real-time animated ambient fluid light backdrop for the 8 Liquid Glass × Fluid Light themes (`A`–`H`).
/// Layered translucently above Apple `.clear` `NSGlassEffectView` on the Dock preview window when enabled,
/// preserving optical water-droplet refraction while infusing subtle living color.
/// Always non-hit-testing (`.allowsHitTesting(false)`) so it never intercepts clicks.
public struct LiquidGlassFlowBackdropView: View {
    public let theme: LiquidGlassFlowTheme
    public var speed: Double
    public var intensity: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(
        theme: LiquidGlassFlowTheme,
        speed: Double = 3.0,
        intensity: Double = 1.0
    ) {
        self.theme = theme
        self.speed = max(1.2, speed)
        self.intensity = intensity
    }

    public var body: some View {
        Group {
            if intensity <= 0.001 {
                Color.clear
            } else {
                TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 : (1.0 / 30.0))) { timeline in
                    let now = timeline.date.timeIntervalSinceReferenceDate
                    let t = reduceMotion ? 0.0 : (now * (3.0 / speed))

                    Canvas { context, size in
                        let w = size.width
                        let h = size.height
                        guard w > 10, h > 10 else { return }

                        switch theme {
                        case .geminiPrism:
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.20 + 0.10 * cos(t * 0.7)), y: h * (0.18 + 0.08 * sin(t * 0.6))),
                                radius: max(w, h) * 0.45,
                                color: Color(red: 0.26, green: 0.52, blue: 0.96).opacity(0.18 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.80 - 0.10 * sin(t * 0.65)), y: h * (0.82 - 0.08 * cos(t * 0.7))),
                                radius: max(w, h) * 0.45,
                                color: Color(red: 0.61, green: 0.45, blue: 0.80).opacity(0.18 * intensity)
                            )

                        case .auroraBreathing:
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 + 0.34 * cos(t * 0.9)), y: h * (0.42 + 0.28 * sin(t * 0.75))),
                                radius: max(w, h) * 0.48,
                                color: Color(red: 0.00, green: 0.96, blue: 0.83).opacity(0.24 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 + 0.36 * cos(t * 0.65 + 2.1)), y: h * (0.58 + 0.30 * sin(t * 0.95 + 1.4))),
                                radius: max(w, h) * 0.50,
                                color: Color(red: 0.66, green: 0.33, blue: 0.97).opacity(0.24 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 + 0.30 * sin(t * 1.1 + 4.0)), y: h * (0.50 + 0.26 * cos(t * 0.8 + 3.1))),
                                radius: max(w, h) * 0.44,
                                color: Color(red: 0.23, green: 0.53, blue: 1.00).opacity(0.22 * intensity)
                            )

                        case .chromaticPrism:
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 + 0.34 * sin(t * 0.85)), y: h * (0.30 + 0.22 * cos(t * 0.95))),
                                radius: max(w, h) * 0.46,
                                color: Color(red: 1.00, green: 0.72, blue: 0.00).opacity(0.22 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 - 0.34 * cos(t * 0.9)), y: h * (0.72 + 0.20 * sin(t * 0.75))),
                                radius: max(w, h) * 0.46,
                                color: Color(red: 1.00, green: 0.18, blue: 0.58).opacity(0.21 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.50 + 0.25 * cos(t * 1.1)), y: h * (0.50 - 0.25 * sin(t * 0.8))),
                                radius: max(w, h) * 0.40,
                                color: Color(red: 0.00, green: 0.82, blue: 1.00).opacity(0.19 * intensity)
                            )

                        case .dynamicPill:
                            for i in 0..<3 {
                                let phase = (t * 0.45 + Double(i) * 0.33).truncatingRemainder(dividingBy: 1.0)
                                let radius = CGFloat(phase) * max(w, h) * 0.62
                                let alpha = (1.0 - phase) * 0.22 * intensity
                                let rect = CGRect(x: w * 0.5 - radius, y: h * 0.5 - radius, width: radius * 2, height: radius * 2)
                                context.stroke(
                                    Path(ellipseIn: rect),
                                    with: .color(Color(red: 0.38, green: 0.65, blue: 0.98).opacity(alpha)),
                                    lineWidth: 2.0
                                )
                            }

                        case .biolumeDeepSea:
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.35 + 0.28 * sin(t * 0.9)), y: h * (0.35 + 0.22 * cos(t * 0.7))),
                                radius: max(w, h) * 0.46,
                                color: Color(red: 0.00, green: 1.00, blue: 0.53).opacity(0.21 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w * (0.68 - 0.28 * cos(t * 0.85)), y: h * (0.68 - 0.22 * sin(t * 0.9))),
                                radius: max(w, h) * 0.46,
                                color: Color(red: 0.00, green: 0.90, blue: 1.00).opacity(0.21 * intensity)
                            )

                        case .cosmicNebula:
                            let nebulaColors: [Color] = [
                                Color(red: 0.49, green: 0.23, blue: 0.93),
                                Color(red: 0.93, green: 0.28, blue: 0.60),
                                Color(red: 0.22, green: 0.74, blue: 0.97)
                            ]
                            for arm in 0..<3 {
                                let angle = t * 0.75 + Double(arm) * (.pi * 2.0 / 3.0)
                                let cx = w * 0.5 + CGFloat(cos(angle)) * w * 0.24
                                let cy = h * 0.5 + CGFloat(sin(angle)) * h * 0.24
                                drawRadialOrb(
                                    in: &context,
                                    center: CGPoint(x: cx, y: cy),
                                    radius: max(w, h) * 0.45,
                                    color: nebulaColors[arm].opacity(0.23 * intensity)
                                )
                            }

                        case .solarGoldFlare:
                            let sunX = w * (0.50 + 0.20 * CGFloat(sin(t * 0.65)))
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: sunX, y: 0),
                                radius: max(w, h) * 0.58,
                                color: Color(red: 0.96, green: 0.62, blue: 0.04).opacity(0.25 * intensity)
                            )
                            drawRadialOrb(
                                in: &context,
                                center: CGPoint(x: w - sunX, y: h * 0.85),
                                radius: max(w, h) * 0.42,
                                color: Color(red: 0.92, green: 0.35, blue: 0.05).opacity(0.18 * intensity)
                            )

                        case .holoPearl:
                            let pearlColors: [Color] = [
                                Color(red: 0.43, green: 0.91, blue: 0.72),
                                Color(red: 0.98, green: 0.66, blue: 0.83),
                                Color(red: 0.77, green: 0.71, blue: 0.99),
                                Color(red: 0.58, green: 0.77, blue: 0.99)
                            ]
                            for i in 0..<4 {
                                let px = w * (0.50 + 0.32 * CGFloat(cos(t * 0.7 + Double(i) * 1.57)))
                                let py = h * (0.50 + 0.28 * CGFloat(sin(t * 0.85 + Double(i) * 1.57)))
                                drawRadialOrb(
                                    in: &context,
                                    center: CGPoint(x: px, y: py),
                                    radius: max(w, h) * 0.46,
                                    color: pearlColors[i].opacity(0.22 * intensity)
                                )
                            }
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func drawRadialOrb(
        in context: inout GraphicsContext,
        center: CGPoint,
        radius: CGFloat,
        color: Color
    ) {
        let rect = CGRect(
            x: center.x - radius,
            y: center.y - radius,
            width: radius * 2,
            height: radius * 2
        )
        let shading = GraphicsContext.Shading.radialGradient(
            Gradient(colors: [color, color.opacity(0.0)]),
            center: center,
            startRadius: 2,
            endRadius: radius
        )
        context.fill(Path(ellipseIn: rect), with: shading)
    }
}

/// Animated 360° Conic AngularGradient border + diagonal specular sweep overlay for Dock preview surfaces and theme tiles.
/// Falls back cleanly to a pure colorless Apple top-lit specular crystal rim when `isEnabled == false`.
/// Always sets `.allowsHitTesting(false)` on decorative overlays so button clicks remain 100% responsive.
private struct LiquidGlassFlowCardModifier: ViewModifier {
    let theme: LiquidGlassFlowTheme
    let speed: Double
    let cornerRadius: CGFloat
    let reverseRotation: Bool
    let isHero: Bool
    let lineWidth: CGFloat?
    let isEnabled: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        if !isEnabled {
            content
                .overlay(
                    shape.strokeBorder(
                        DesignTokens.HDR.rimGradient(
                            topOpacity: isHero ? 0.34 : 0.22,
                            bottomOpacity: isHero ? 0.08 : 0.05
                        ),
                        lineWidth: lineWidth ?? (isHero ? 0.8 : 0.65)
                    )
                    .allowsHitTesting(false)
                )
        } else {
            content
                .overlay(
                    TimelineView(.animation(minimumInterval: reduceMotion ? 1.0 : (1.0 / 30.0))) { timeline in
                        let now = timeline.date.timeIntervalSinceReferenceDate
                        let cycle = max(1.2, speed)
                        let rawProgress = (now / cycle).truncatingRemainder(dividingBy: 1.0)
                        let angleDegrees = reduceMotion
                            ? 35.0
                            : (reverseRotation ? (360.0 - rawProgress * 360.0) : (rawProgress * 360.0))

                        let sweepPhase = CGFloat(rawProgress) * 1.8 - 0.4

                        ZStack {
                            if isHero && !reduceMotion {
                                GeometryReader { geo in
                                    let w = geo.size.width
                                    let beamWidth = max(60, w * 0.44)
                                    LinearGradient(
                                        colors: [
                                            theme.primaryAccent.opacity(0.0),
                                            theme.primaryAccent.opacity(0.10),
                                            theme.secondaryAccent.opacity(0.13),
                                            theme.secondaryAccent.opacity(0.0)
                                        ],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                    .frame(width: beamWidth)
                                    .offset(x: sweepPhase * (w + beamWidth) - beamWidth * 0.5)
                                }
                                .clipShape(shape)
                            }

                            shape.strokeBorder(
                                AngularGradient(
                                    gradient: Gradient(colors: theme.ringColors),
                                    center: .center,
                                    angle: .degrees(angleDegrees)
                                ),
                                lineWidth: lineWidth ?? (isHero ? 1.45 : 0.95)
                            )
                        }
                    }
                    .allowsHitTesting(false)
                )
        }
    }
}

public extension View {
    func almostFlowCard(
        theme: LiquidGlassFlowTheme,
        speed: Double = 3.0,
        cornerRadius: CGFloat = 11,
        reverseRotation: Bool = false,
        isHero: Bool = false,
        lineWidth: CGFloat? = nil,
        isEnabled: Bool = true
    ) -> some View {
        modifier(
            LiquidGlassFlowCardModifier(
                theme: theme,
                speed: speed,
                cornerRadius: cornerRadius,
                reverseRotation: reverseRotation,
                isHero: isHero,
                lineWidth: lineWidth,
                isEnabled: isEnabled
            )
        )
    }
}
