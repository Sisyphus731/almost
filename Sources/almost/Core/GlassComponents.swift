import SwiftUI

// MARK: - Native Liquid Glass Modifiers

private struct LiquidGlassShapeModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    let interactive: Bool
    let tint: Color?
    let prominentRim: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(shape.fill(.regularMaterial))
                .overlay(
                    shape.strokeBorder(DesignTokens.Surface.hairlineBorder(for: colorScheme), lineWidth: 1)
                )
        } else {
            content
                .contentShape(shape)
                .background(
                    shape.fill(
                        colorScheme == .light
                            ? Color.white.opacity(0.08)
                            : Color.black.opacity(0.14)
                    )
                )
                .glassEffect(resolvedGlass, in: shape)
                .overlay(
                    shape.strokeBorder(
                        prominentRim
                            ? AnyShapeStyle(DesignTokens.HDR.rimGradient(topOpacity: colorScheme == .light ? 0.52 : 0.28, bottomOpacity: 0.06))
                            : AnyShapeStyle(DesignTokens.Surface.hairlineBorder(for: colorScheme)),
                        lineWidth: prominentRim ? 0.70 : 0.55
                    )
                    .allowsHitTesting(false)
                )
                .contentShape(shape)
        }
    }

    private var resolvedGlass: Glass {
        // Use macOS 26/27 native `Glass.clear` optical lens shader WITHOUT injecting a heavy opaque tint
        // when `tint == nil`, preserving 100% water-droplet edge refraction and transparent center.
        var glass: Glass = .clear
        if let tint {
            glass = glass.tint(tint)
        }
        return glass
    }
}

public extension View {
    func almostGlass<S: InsettableShape>(
        in shape: S,
        interactive: Bool = false,
        tint: Color? = nil,
        prominentRim: Bool = true
    ) -> some View {
        modifier(
            LiquidGlassShapeModifier(
                shape: shape,
                interactive: interactive,
                tint: tint,
                prominentRim: prominentRim
            )
        )
    }

    func almostGlassCard(
        cornerRadius: CGFloat = DesignTokens.CornerRadius.md,
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        almostGlass(
            in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
            interactive: interactive,
            tint: tint,
            prominentRim: true
        )
    }

    func almostGlassCapsule(
        interactive: Bool = false,
        tint: Color? = nil
    ) -> some View {
        almostGlass(
            in: Capsule(),
            interactive: interactive,
            tint: tint,
            prominentRim: false
        )
    }
}

// MARK: - GlassCard Container

public struct GlassCard<Content: View>: View {
    public var cornerRadius: CGFloat
    public var padding: CGFloat
    public var interactive: Bool
    public var tint: Color?
    private let content: Content

    public init(
        cornerRadius: CGFloat = DesignTokens.CornerRadius.md,
        padding: CGFloat = DesignTokens.Spacing.md,
        interactive: Bool = false,
        tint: Color? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.cornerRadius = cornerRadius
        self.padding = padding
        self.interactive = interactive
        self.tint = tint
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .almostGlassCard(
                cornerRadius: cornerRadius,
                interactive: interactive,
                tint: tint
            )
    }
}

// MARK: - GlassButtonStyle

/// A Liquid Glass button style that leverages `.glassEffect(.clear, in: ...)` with tactile press scaling.
public struct GlassButtonStyle: ButtonStyle {
    public var cornerRadius: CGFloat
    public var tint: Color?
    public var isProminent: Bool
    public var horizontalPadding: CGFloat
    public var verticalPadding: CGFloat

    public init(
        cornerRadius: CGFloat = DesignTokens.CornerRadius.sm,
        tint: Color? = nil,
        isProminent: Bool = false,
        horizontalPadding: CGFloat = 12,
        verticalPadding: CGFloat = 7
    ) {
        self.cornerRadius = cornerRadius
        self.tint = tint
        self.isProminent = isProminent
        self.horizontalPadding = horizontalPadding
        self.verticalPadding = verticalPadding
    }

    public func makeBody(configuration: Configuration) -> some View {
        let effectiveTint: Color? = {
            if let tint {
                return tint.opacity(configuration.isPressed ? 0.34 : (isProminent ? 0.24 : 0.14))
            } else if isProminent {
                return DesignTokens.SemanticColor.accentCyan.opacity(configuration.isPressed ? 0.32 : 0.20)
            }
            return nil
        }()

        configuration.label
            .font(DesignTokens.Typography.callout)
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, verticalPadding)
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .almostGlass(
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous),
                interactive: true,
                tint: effectiveTint,
                prominentRim: isProminent
            )
            .scaleEffect(configuration.isPressed ? 0.975 : 1.0)
            .animation(.spring(response: 0.22, dampingFraction: 0.75), value: configuration.isPressed)
    }
}

public extension ButtonStyle where Self == GlassButtonStyle {
    static var almostGlass: GlassButtonStyle {
        GlassButtonStyle()
    }

    static func almostGlass(
        tint: Color? = nil,
        isProminent: Bool = false,
        cornerRadius: CGFloat = DesignTokens.CornerRadius.sm
    ) -> GlassButtonStyle {
        GlassButtonStyle(cornerRadius: cornerRadius, tint: tint, isProminent: isProminent)
    }
}

// MARK: - Status Indicators

public struct GlassIconBadge: View {
    public let symbolName: String
    public var tint: Color
    public var size: CGFloat

    public init(
        symbolName: String,
        tint: Color = DesignTokens.SemanticColor.accentCyan,
        size: CGFloat = 32
    ) {
        self.symbolName = symbolName
        self.tint = tint
        self.size = size
    }

    public var body: some View {
        ZStack {
            Image(systemName: symbolName)
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(tint)
                .symbolRenderingMode(.hierarchical)
        }
        .frame(width: size, height: size)
        .almostGlass(
            in: RoundedRectangle(cornerRadius: size * 0.30, style: .continuous),
            interactive: false,
            tint: tint.opacity(0.18),
            prominentRim: true
        )
    }
}

public struct StatusCapsuleIndicator: View {
    public let label: String
    public let color: Color
    public var isMonospaced: Bool

    public init(label: String, color: Color, isMonospaced: Bool = false) {
        self.label = label
        self.color = color
        self.isMonospaced = isMonospaced
    }

    public var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
                .shadow(color: color.opacity(0.6), radius: 2.5)

            Text(label)
                .font(isMonospaced ? DesignTokens.Typography.monoSmall : DesignTokens.Typography.badge)
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .fixedSize(horizontal: true, vertical: false)
        .almostGlassCapsule(interactive: false, tint: color.opacity(0.14))
    }
}
