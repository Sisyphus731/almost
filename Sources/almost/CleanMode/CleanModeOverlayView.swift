import SwiftUI

/// Full-screen pure black overlay view with a centered macOS 26/27 Liquid Glass hint capsule
/// and 6-dot `⌘ Command` unlock progress indicator.
public struct CleanModeOverlayView: View {
    @ObservedObject var controller: CleanModeController

    public init(controller: CleanModeController = .shared) {
        self.controller = controller
    }

    public var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()

            centralGlassCapsule
                .opacity(controller.hudOpacity)
                .scaleEffect(controller.currentUnlockCount > 0 ? 1.015 : 1.0)
                .animation(.easeInOut(duration: 0.45), value: controller.isHUDDimmed)
                .animation(.spring(response: 0.22, dampingFraction: 0.72), value: controller.currentUnlockCount)
        }
        .environment(\.colorScheme, .dark)
    }

    private var centralGlassCapsule: some View {
        GlassEffectContainer(spacing: 16) {
            VStack(spacing: 18) {
                HStack(spacing: 10) {
                    GlassIconBadge(
                        symbolName: controller.currentUnlockCount > 0 ? "command.circle.fill" : "lock.display",
                        tint: controller.currentUnlockCount > 0
                            ? DesignTokens.SemanticColor.accentCyan
                            : DesignTokens.SemanticColor.warning,
                        size: 42
                    )

                    StatusCapsuleIndicator(
                        label: controller.currentUnlockCount > 0
                            ? "解锁进度 \(controller.currentUnlockCount) / \(controller.requiredUnlockTapCount)"
                            : "安全锁定中",
                        color: controller.currentUnlockCount > 0
                            ? DesignTokens.SemanticColor.accentCyan
                            : DesignTokens.SemanticColor.warning,
                        isMonospaced: true
                    )
                }

                VStack(spacing: 7) {
                    Text("清洁模式已开启 · 屏幕与键鼠已锁定")
                        .font(.system(size: 18, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.95))

                    HStack(spacing: 6) {
                        Text("连按 6 次")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))

                        HStack(spacing: 3) {
                            Image(systemName: "command")
                                .font(.system(size: 11.5, weight: .bold))
                            Text("Command")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                        .foregroundStyle(DesignTokens.SemanticColor.accentCyan)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .almostGlassCapsule(
                            interactive: false,
                            tint: DesignTokens.SemanticColor.accentCyan.opacity(0.20)
                        )

                        Text("键解除")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.72))
                    }
                }

                unlockProgressDots

                Text(
                    controller.currentUnlockCount > 0
                        ? "继续敲击 ⌘ Command 键（还需 \(max(0, controller.requiredUnlockTapCount - controller.currentUnlockCount)) 次即可解锁）"
                        : "放心擦拭屏幕、键盘与触控板 · 任意按键可唤醒此提示"
                )
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.white.opacity(0.46))
                .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 34)
            .padding(.vertical, 26)
            .frame(maxWidth: 430)
            .almostGlassCard(
                cornerRadius: DesignTokens.CornerRadius.xl,
                interactive: false,
                tint: controller.currentUnlockCount > 0
                    ? DesignTokens.SemanticColor.accentCyan.opacity(0.10)
                    : Color.white.opacity(0.03)
            )
        }
    }

    private var unlockProgressDots: some View {
        HStack(spacing: 12) {
            ForEach(0..<controller.requiredUnlockTapCount, id: \.self) { index in
                let isCompleted = index < controller.currentUnlockCount
                ZStack {
                    Circle()
                        .fill(
                            isCompleted
                                ? DesignTokens.SemanticColor.accentCyan
                                : Color.white.opacity(0.16)
                        )
                        .frame(width: 12, height: 12)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    isCompleted
                                        ? Color.white.opacity(0.85)
                                        : Color.white.opacity(0.22),
                                    lineWidth: isCompleted ? 1.2 : 0.8
                                )
                        )
                        .shadow(
                            color: isCompleted
                                ? DesignTokens.SemanticColor.accentCyan.opacity(0.85)
                                : .clear,
                            radius: isCompleted ? 7 : 0
                        )
                        .scaleEffect(isCompleted ? 1.22 : 1.0)
                }
                .frame(width: 16, height: 16)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .almostGlassCapsule(
            interactive: false,
            tint: controller.currentUnlockCount > 0
                ? DesignTokens.SemanticColor.accentCyan.opacity(0.12)
                : Color.white.opacity(0.04)
        )
        .animation(.spring(response: 0.18, dampingFraction: 0.68), value: controller.currentUnlockCount)
    }
}
