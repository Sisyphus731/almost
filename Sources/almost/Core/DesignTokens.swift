import AppKit
import SwiftUI

// MARK: - Design Tokens

public enum DesignTokens {
    public enum Spacing {
        public static let sm: CGFloat = 8
        public static let md: CGFloat = 12
        public static let xl: CGFloat = 20
    }

    public enum CornerRadius {
        public static let sm: CGFloat = 10
        public static let md: CGFloat = 14
        public static let xl: CGFloat = 24
    }

    /// Unified Liquid Glass foreground typography & icon tokens (pure Apple SDR white hierarchy,
    /// zero artificial HDR over-bloom, crystal-clear over both bright wallpapers and dark windows).
    public enum GlassText {
        public static let primary = Color.white.opacity(0.96)
        public static let secondary = Color.white.opacity(0.74)
        public static let tertiary = Color.white.opacity(0.56)
    }

    public enum HDR {
        public static let specularWhite = GlassText.primary

        public static let crispWhite = Color.white.opacity(0.92)

        public static let cyanGlow = Color(red: 0.22, green: 0.84, blue: 0.98)

        public static let emeraldGlow = Color(red: 0.18, green: 0.88, blue: 0.54)

        public static let violetGlow = Color(red: 0.64, green: 0.50, blue: 1.0)

        public static func rimGradient(
            topOpacity: Double = 0.32,
            bottomOpacity: Double = 0.08
        ) -> LinearGradient {
            LinearGradient(
                colors: [
                    Color.white.opacity(topOpacity),
                    Color.white.opacity(bottomOpacity)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    public enum Typography {
        public static let headline = Font.system(size: 13, weight: .semibold)
        public static let callout = Font.system(size: 11.5, weight: .medium)
        public static let caption = Font.system(size: 10.5, weight: .regular)
        public static let badge = Font.system(size: 10.5, weight: .semibold, design: .rounded)
        public static let monoSmall = Font.system(size: 11, weight: .medium, design: .monospaced)

        public static func menuBarFont(size: CGFloat = 11.5) -> NSFont {
            NSFont.monospacedDigitSystemFont(ofSize: size, weight: .medium)
        }
    }

    public enum SemanticColor {
        public static let normal = Color(red: 0.16, green: 0.84, blue: 0.52)
        public static let warning = Color(red: 1.00, green: 0.62, blue: 0.16)
        public static let danger = Color(red: 1.00, green: 0.30, blue: 0.34)
        public static let accentCyan = Color(red: 0.18, green: 0.82, blue: 0.98)
        public static let accentViolet = Color(red: 0.56, green: 0.42, blue: 0.98)

        public static func statusColor(forPercentage percent: Double, warningThreshold: Double = 65, dangerThreshold: Double = 85) -> Color {
            let normalized = percent <= 1.0 && warningThreshold > 1.0 ? percent * 100.0 : percent
            if normalized >= dangerThreshold {
                return danger
            } else if normalized >= warningThreshold {
                return warning
            } else {
                return normal
            }
        }

        public static func temperatureColor(celsius: Double) -> Color {
            statusColor(forPercentage: celsius, warningThreshold: 70.0, dangerThreshold: 88.0)
        }
    }

    public enum Surface {
        public static func hairlineBorder(for scheme: ColorScheme) -> Color {
            let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
            return scheme == .light
                ? Color.black.opacity(highContrast ? 0.20 : 0.08)
                : Color.white.opacity(highContrast ? 0.26 : 0.12)
        }
    }
}
