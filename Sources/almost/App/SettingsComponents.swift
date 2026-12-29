import AppKit
import SwiftUI

// MARK: - Native macOS Sidebar Translucent Material (`NSVisualEffectView(.sidebar)`)

struct SettingsSidebarBackdrop: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .followsWindowActiveState
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = .sidebar
        nsView.blendingMode = .behindWindow
        nsView.state = .followsWindowActiveState
    }
}

// MARK: - Adaptive Settings Surface Palette (Crisp in Both Light Mode & Dark Mode)

enum SettingsPalette {
    static func canvasBackground(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(nsColor: .windowBackgroundColor)
            : Color(nsColor: .underPageBackgroundColor)
    }

    static func cardFill(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.048)
            : Color(nsColor: .controlBackgroundColor)
    }

    static func cardBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color.white.opacity(0.10)
            : Color.black.opacity(0.08)
    }

    static func tileFill(for scheme: ColorScheme, isSelected: Bool = false) -> Color {
        if isSelected {
            return Color.accentColor.opacity(scheme == .dark ? 0.16 : 0.10)
        }
        return scheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.032)
    }

    static func previewStageFill(for scheme: ColorScheme) -> Color {
        // Preview thumbnails intentionally use a dark desktop contrast well in both schemes
        scheme == .dark ? Color.black.opacity(0.32) : Color(red: 0.14, green: 0.16, blue: 0.21)
    }

    static func tileBorder(for scheme: ColorScheme, isSelected: Bool = false) -> Color {
        if isSelected {
            return Color.accentColor
        }
        return scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.09)
    }

    static func dividerColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.08)
    }

    static func keycapFill(for scheme: ColorScheme, isActive: Bool = false) -> Color {
        if isActive {
            return Color.accentColor.opacity(scheme == .dark ? 0.20 : 0.12)
        }
        return scheme == .dark ? Color.white.opacity(0.075) : Color.white
    }

    static func keycapBorder(for scheme: ColorScheme, isActive: Bool = false) -> Color {
        if isActive {
            return Color.accentColor
        }
        return scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.14)
    }
}

// MARK: - Open-UI Tactile Spring Press Style (Not Boring Camera 1889615784 / 1186950257)

/// Subtle, critically-damped tactile press feedback (`0.975` scale-down on press, snappy spring settle)
/// that degrades cleanly to static instant state when macOS Reduce Motion is enabled.
struct TactilePressButtonStyle: ButtonStyle {
    var pressedScale: CGFloat = 0.975
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect((!reduceMotion && configuration.isPressed) ? pressedScale : 1.0)
            .animation(
                reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.78),
                value: configuration.isPressed
            )
    }
}

// MARK: - Standardized Reusable Settings Building Blocks

struct SettingsSidebarButtonStyle: ButtonStyle {
    let isSelected: Bool
    @Environment(\.colorScheme) private var colorScheme

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7.5, style: .continuous)

        configuration.label
            .background(
                shape.fill(
                    isSelected
                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.22 : 0.14)
                        : (configuration.isPressed ? Color.primary.opacity(0.06) : Color.clear)
                )
            )
            .overlay(
                shape.strokeBorder(
                    isSelected
                        ? Color.accentColor.opacity(colorScheme == .dark ? 0.30 : 0.18)
                        : Color.clear,
                    lineWidth: 0.6
                )
            )
            .contentShape(shape)
    }
}

struct SettingsSectionTitle: View {
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 2)
    }
}

struct SettingsInfoPopoverButton: View {
    let title: String
    let message: String

    @State private var isPresented: Bool = false

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(message)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(message)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(width: 280, alignment: .leading)
        }
    }
}

/// Adaptive macOS System Settings grouped container — crisp translucent elevation in Dark Mode,
/// clean paper-white surface with hairline border in Light Mode.
struct SettingsGroupCard<Content: View>: View {
    let content: Content
    @Environment(\.colorScheme) private var colorScheme

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)

        content
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                shape
                    .fill(SettingsPalette.cardFill(for: colorScheme))
                    .shadow(
                        color: colorScheme == .light ? Color.black.opacity(0.035) : .clear,
                        radius: 2,
                        x: 0,
                        y: 1
                    )
            )
            .overlay(
                shape
                    .strokeBorder(SettingsPalette.cardBorder(for: colorScheme), lineWidth: 0.75)
                    .allowsHitTesting(false)
            )
    }
}

struct SettingsDivider: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(SettingsPalette.dividerColor(for: colorScheme))
            .frame(height: 0.75)
    }
}

/// Refined 15pt monochrome SF Symbol lead glyph for Settings rows (replaces legacy 32/36px solid rainbow blocks).
struct SettingsRowGlyph: View {
    let symbolName: String
    var tint: Color = .secondary

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: 14.5, weight: .medium))
            .foregroundStyle(tint)
            .frame(width: 20, height: 20, alignment: .center)
    }
}

struct SettingsRowHeader: View {
    let symbolName: String?
    let iconColor: Color
    let title: String
    let subtitle: String?
    var infoTooltip: String? = nil

    init(
        symbolName: String? = nil,
        iconColor: Color = .secondary,
        title: String,
        subtitle: String? = nil,
        infoTooltip: String? = nil
    ) {
        self.symbolName = symbolName
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.infoTooltip = infoTooltip
    }

    var body: some View {
        HStack(spacing: 10) {
            if let symbolName {
                SettingsRowGlyph(symbolName: symbolName, tint: iconColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)

                    if let infoTooltip {
                        SettingsInfoPopoverButton(title: title, message: infoTooltip)
                    }
                }

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: 0)
        }
    }
}

struct SettingsControlRow<Trailing: View>: View {
    let symbolName: String?
    let iconColor: Color
    let title: String
    let subtitle: String?
    var infoTooltip: String? = nil
    var spacerMinLength: CGFloat? = nil
    let trailing: Trailing

    init(
        symbolName: String? = nil,
        iconColor: Color = .secondary,
        title: String,
        subtitle: String? = nil,
        infoTooltip: String? = nil,
        spacerMinLength: CGFloat? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.symbolName = symbolName
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self.infoTooltip = infoTooltip
        self.spacerMinLength = spacerMinLength
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            if let symbolName {
                SettingsRowGlyph(symbolName: symbolName, tint: iconColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if let infoTooltip {
                        SettingsInfoPopoverButton(title: title, message: infoTooltip)
                    }
                }

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .regular))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer(minLength: spacerMinLength ?? 12)
            trailing
        }
    }
}

/// Native macOS System Accent Blue toggle switch.
struct SettingsSwitch: View {
    @Binding var isOn: Bool

    var body: some View {
        Toggle("", isOn: $isOn)
            .labelsHidden()
            .toggleStyle(.switch)
            .tint(.accentColor)
    }
}

struct SettingsSliderRow: View {
    let symbolName: String?
    let iconColor: Color
    let title: String
    let subtitle: String?
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let formattedValue: String
    var isDisabled: Bool = false

    init(
        symbolName: String? = nil,
        iconColor: Color = .secondary,
        title: String,
        subtitle: String? = nil,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        formattedValue: String,
        isDisabled: Bool = false
    ) {
        self.symbolName = symbolName
        self.iconColor = iconColor
        self.title = title
        self.subtitle = subtitle
        self._value = value
        self.range = range
        self.step = step
        self.formattedValue = formattedValue
        self.isDisabled = isDisabled
    }

    var body: some View {
        SettingsControlRow(
            symbolName: symbolName,
            iconColor: iconColor,
            title: title,
            subtitle: subtitle,
            spacerMinLength: 16
        ) {
            Slider(value: $value, in: range, step: step)
                .frame(width: 172)
                .disabled(isDisabled)

            Text(formattedValue)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .trailing)
        }
    }
}

/// Tactile lightweight keyboard keycap pill (crisp in both Light Mode and Dark Mode).
struct KeycapBadgeView: View {
    let text: String
    var isActive: Bool = false
    var isDimmed: Bool = false

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

        Text(text)
            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(
                isActive
                    ? Color.accentColor
                    : (isDimmed ? Color.secondary : Color.primary)
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(
                shape
                    .fill(SettingsPalette.keycapFill(for: colorScheme, isActive: isActive))
                    .shadow(
                        color: colorScheme == .light ? Color.black.opacity(0.08) : Color.black.opacity(0.32),
                        radius: 0.6,
                        x: 0,
                        y: 1
                    )
            )
            .overlay(
                shape
                    .strokeBorder(
                        SettingsPalette.keycapBorder(for: colorScheme, isActive: isActive),
                        lineWidth: isActive ? 1.2 : 0.75
                    )
            )
    }
}

extension View {
    func settingsTile(
        scheme: ColorScheme,
        cornerRadius: CGFloat = 9,
        isSelected: Bool = false,
        lineWidth: CGFloat = 0.75
    ) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(SettingsPalette.tileFill(for: scheme, isSelected: isSelected))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(SettingsPalette.tileBorder(for: scheme, isSelected: isSelected), lineWidth: lineWidth)
            )
    }
}

struct SettingsFootnoteRow: View {
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)

            Text(text)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct SettingsActionButton: View {
    let title: String
    var symbolName: String? = nil
    var isProminent: Bool = false
    var isDestructive: Bool = false
    let action: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let symbolName {
                    Image(systemName: symbolName)
                        .font(.system(size: 11.5, weight: .medium))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(
                isProminent
                    ? Color.white
                    : (isDestructive ? DesignTokens.SemanticColor.danger : Color.primary)
            )
            .padding(.horizontal, 11)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(
                        isProminent
                            ? Color.accentColor
                            : (isDestructive
                                ? DesignTokens.SemanticColor.danger.opacity(colorScheme == .dark ? 0.14 : 0.08)
                                : SettingsPalette.tileFill(for: colorScheme))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .strokeBorder(
                        isProminent
                            ? Color.accentColor
                            : (isDestructive
                                ? DesignTokens.SemanticColor.danger.opacity(0.35)
                                : SettingsPalette.tileBorder(for: colorScheme)),
                        lineWidth: 0.75
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct VisualPreviewChoiceCard<Preview: View>: View {
    let title: String
    let isSelected: Bool
    var usesAdaptiveTileSurface: Bool = false
    let action: () -> Void
    let preview: Preview

    @Environment(\.colorScheme) private var colorScheme

    init(
        title: String,
        isSelected: Bool,
        usesAdaptiveTileSurface: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder preview: () -> Preview
    ) {
        self.title = title
        self.isSelected = isSelected
        self.usesAdaptiveTileSurface = usesAdaptiveTileSurface
        self.action = action
        self.preview = preview()
    }

    var body: some View {
        let stageFill = usesAdaptiveTileSurface
            ? SettingsPalette.tileFill(for: colorScheme, isSelected: isSelected)
            : SettingsPalette.previewStageFill(for: colorScheme)
        let borderColor = usesAdaptiveTileSurface
            ? SettingsPalette.tileBorder(for: colorScheme, isSelected: isSelected)
            : (isSelected ? Color.accentColor : SettingsPalette.tileBorder(for: colorScheme))

        Button(action: action) {
            VStack(spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(stageFill)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)

                    preview
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(
                            borderColor,
                            lineWidth: isSelected ? 1.6 : 0.75
                        )
                )

                Text(title)
                    .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct StatusTrioContentChoiceTile: View {
    let title: String
    let sample: String
    let symbolName: String
    @Binding var isOn: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button {
            isOn.toggle()
        } label: {
            VStack(spacing: 5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .fill(SettingsPalette.tileFill(for: colorScheme, isSelected: isOn))
                        .frame(height: 46)

                    VStack(spacing: 3) {
                        Image(systemName: symbolName)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(isOn ? Color.accentColor : .secondary)
                        Text(sample)
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(isOn ? .primary : .tertiary)
                            .lineLimit(1)
                    }
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                        .strokeBorder(
                            SettingsPalette.tileBorder(for: colorScheme, isSelected: isOn),
                            lineWidth: isOn ? 1.6 : 0.75
                        )
                )

                Text(title)
                    .font(.system(size: 11, weight: isOn ? .semibold : .regular))
                    .foregroundStyle(isOn ? .primary : .secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
