import AppKit
import CoreGraphics
import SwiftUI

// MARK: - ScreenshotEditorView (Vorssaint-Style Liquid Glass Workbench)

public struct ScreenshotEditorView: View {
    public let captureResult: ScreenshotCaptureResult
    @ObservedObject public var model: ScreenshotEditorModel

    public var onCopyAndClose: (CGImage, CGSize) -> Void
    public var onSaveToDesktop: (CGImage) -> Void
    public var onPinToDesktop: (CGImage, CGSize) -> Void

    @State private var isFilledTextCapsule: Bool = true

    public init(
        captureResult: ScreenshotCaptureResult,
        model: ScreenshotEditorModel,
        onCopyAndClose: @escaping (CGImage, CGSize) -> Void,
        onSaveToDesktop: @escaping (CGImage) -> Void,
        onPinToDesktop: @escaping (CGImage, CGSize) -> Void
    ) {
        self.captureResult = captureResult
        self.model = model
        self.onCopyAndClose = onCopyAndClose
        self.onSaveToDesktop = onSaveToDesktop
        self.onPinToDesktop = onPinToDesktop
    }

    public var body: some View {
        VStack(spacing: 0) {
            topPrimaryToolbar
                .padding(.horizontal, 18)
                .padding(.top, 10)
                .padding(.bottom, 10)

            Divider().opacity(0.20)

            secondaryInspectorBar
                .padding(.horizontal, 18)
                .padding(.vertical, 9)

            Divider().opacity(0.20)

            ZStack {
                Color.black.opacity(0.32)

                ScreenshotInteractiveCanvasView(
                    captureResult: captureResult,
                    model: model,
                    isFilledTextCapsule: $isFilledTextCapsule
                )
                .padding(20)

                if let anchor = model.pendingTextAnchor {
                    floatingTextInputOverlay(anchor: anchor)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider().opacity(0.20)

            bottomActionBar
                .padding(.horizontal, 18)
                .padding(.vertical, 12)
        }
        .frame(minWidth: 820, minHeight: 560)
    }

    // MARK: - 1. Primary Toolbar (10 Tools + Undo/Redo/Clear + Backdrop Beautifier)

    private var topPrimaryToolbar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(ScreenshotAnnotationTool.allCases) { tool in
                    EditorToolButton(
                        tool: tool,
                        isSelected: model.selectedTool == tool
                    ) {
                        model.selectedTool = tool
                    }
                }
            }
            .padding(4)
            .almostGlassCard(cornerRadius: 11, interactive: false)

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                EditorActionIconButton(
                    symbolName: "arrow.uturn.backward",
                    tooltip: "撤销上一步标注 (⌘Z)",
                    isDisabled: !model.canUndo
                ) {
                    model.undo()
                }

                EditorActionIconButton(
                    symbolName: "arrow.uturn.forward",
                    tooltip: "重做标注 (⌘⇧Z)",
                    isDisabled: !model.canRedo
                ) {
                    model.redo()
                }

                EditorActionIconButton(
                    symbolName: "trash",
                    tooltip: model.selectedItemID != nil ? "删除选中标注 (Delete)" : "清空全部标注",
                    isDisabled: model.items.isEmpty
                ) {
                    if model.selectedItemID != nil {
                        _ = model.deleteSelectedItem()
                    } else {
                        model.clearAll()
                    }
                }
            }
            .padding(4)
            .almostGlassCard(cornerRadius: 10, interactive: false)

            HStack(spacing: 5) {
                ForEach(ScreenshotBackdropStyle.allCases) { style in
                    BackdropSwatchButton(
                        style: style,
                        isSelected: model.backdropStyle == style
                    ) {
                        withAnimation(.easeInOut(duration: 0.16)) {
                            model.backdropStyle = style
                            FeatureToggles.shared.screenshotDefaultBackdrop = style
                        }
                    }
                }
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 5)
            .almostGlassCard(cornerRadius: 10, interactive: false)
        }
    }

    // MARK: - 2. Secondary Inspector Bar (7 Colors + 3 Stroke Widths + Contextual Options)

    private var secondaryInspectorBar: some View {
        HStack(spacing: 16) {
            HStack(spacing: 8) {
                Text("色彩")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                ForEach(ScreenshotPaletteColor.allCases) { paletteColor in
                    let isSelected = (model.selectedColor == paletteColor)
                    Button {
                        model.selectedColor = paletteColor
                    } label: {
                        ZStack {
                            Circle()
                                .fill(paletteColor.swiftUIColor)
                                .frame(width: 20, height: 20)
                                .shadow(
                                    color: paletteColor.swiftUIColor.opacity(isSelected ? 0.65 : 0.2),
                                    radius: isSelected ? 4 : 1.5
                                )

                            Circle()
                                .strokeBorder(
                                    isSelected ? Color.white : Color.white.opacity(0.25),
                                    lineWidth: isSelected ? 2.2 : 0.8
                                )
                                .frame(width: 24, height: 24)
                        }
                        .frame(width: 26, height: 26)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("\(paletteColor.title) (\(paletteColor.hexString))")
                }
            }

            Divider()
                .frame(height: 18)
                .opacity(0.25)

            HStack(spacing: 6) {
                Text(model.selectedTool == .mosaic ? "马赛克粒度" : "粗细")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)

                ForEach(ScreenshotStrokeWidthPreset.allCases) { preset in
                    let isSelected = (model.strokePreset == preset)
                    Button {
                        model.strokePreset = preset
                    } label: {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isSelected ? Color.white : Color.secondary)
                                .frame(
                                    width: preset == .thin ? 4.5 : (preset == .regular ? 7 : 9.5),
                                    height: preset == .thin ? 4.5 : (preset == .regular ? 7 : 9.5)
                                )
                            Text(preset.title)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                        }
                        .foregroundStyle(isSelected ? .white : .secondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.08))
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            if model.selectedTool == .counter {
                Divider()
                    .frame(height: 18)
                    .opacity(0.25)

                HStack(spacing: 8) {
                    Text("下个序号: #\(model.nextCounterValue)")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(model.selectedColor.swiftUIColor)

                    Button {
                        model.resetCounter()
                    } label: {
                        Text("重置为 1")
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.09))
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } else if model.selectedTool == .text {
                Divider()
                    .frame(height: 18)
                    .opacity(0.25)

                Button {
                    isFilledTextCapsule.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isFilledTextCapsule ? "capsule.fill" : "capsule")
                            .font(.system(size: 11))
                        Text(isFilledTextCapsule ? "实心彩色胶囊" : "暗黑描边胶囊")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.09))
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            Text(model.selectedTool.tooltip)
                .font(.system(size: 11, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    // MARK: - 3. Floating Text Annotation Input Overlay

    private func floatingTextInputOverlay(anchor: CGPoint) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "textformat")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(model.selectedColor.swiftUIColor)

                Text("添加文字标注")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)

                Spacer()

                Button {
                    isFilledTextCapsule.toggle()
                } label: {
                    Text(isFilledTextCapsule ? "实心胶囊" : "暗黑描边")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(0.10))
                        )
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                TextField("输入标注文字，按 Return 确认…", text: $model.pendingTextDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 13))
                    .frame(width: 260)
                    .onSubmit {
                        commitPendingText(at: anchor)
                    }

                Button {
                    commitPendingText(at: anchor)
                } label: {
                    Text("确认")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.accentColor)
                        )
                }
                .buttonStyle(.plain)

                Button {
                    model.pendingTextAnchor = nil
                    model.pendingTextDraft = ""
                } label: {
                    Text("取消")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .almostGlassCard(cornerRadius: 14, interactive: false)
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: 8)
    }

    private func commitPendingText(at anchor: CGPoint) {
        _ = model.addText(
            model.pendingTextDraft,
            at: anchor,
            isFilledCapsule: isFilledTextCapsule
        )
        model.pendingTextDraft = ""
        model.pendingTextAnchor = nil
    }

    // MARK: - 4. Bottom Action Bar (Dimensions + Pin + Save + Copy & Close)

    private var bottomActionBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Image(systemName: "photo")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("\(captureResult.dimensionsSummary) · \(model.items.count) 处标注")
                        .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(Color.primary.opacity(0.07))
                )

                if let banner = model.statusBannerMessage {
                    Text(banner)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(DesignTokens.SemanticColor.normal)
                        .lineLimit(1)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                EditorFooterButton(
                    symbolName: "pin.fill",
                    title: "转为桌面贴图",
                    isPrimary: false
                ) {
                    let rendered = renderCurrentComposite()
                    onPinToDesktop(rendered.cgImage, rendered.pointSize)
                }
                .help("将标注后的高清截图悬浮置顶贴在桌面上")

                EditorFooterButton(
                    symbolName: "square.and.arrow.down",
                    title: "保存到桌面 (⌘S)",
                    isPrimary: false
                ) {
                    let rendered = renderCurrentComposite()
                    onSaveToDesktop(rendered.cgImage)
                }
                .help("保存高清 PNG 到桌面 (⌘S)")

                EditorFooterButton(
                    symbolName: "doc.on.doc.fill",
                    title: "复制标注图并关闭 (⌘C / ↵)",
                    isPrimary: true
                ) {
                    let rendered = renderCurrentComposite()
                    onCopyAndClose(rendered.cgImage, rendered.pointSize)
                }
                .help("将标注后的 Retina 高清图像写入剪贴板并关闭窗口 (⌘C 或 Return)")
            }
        }
    }

    private func renderCurrentComposite() -> (cgImage: CGImage, pointSize: CGSize) {
        ScreenshotRenderer.renderComposite(for: captureResult, items: model.items, backdrop: model.backdropStyle)
    }
}


// MARK: - Reusable Editor Toolbar Buttons

private struct EditorToolButton: View {
    let tool: ScreenshotAnnotationTool
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: tool.symbolName)
                        .font(.system(size: 13.5, weight: .semibold))
                        .frame(width: 26, height: 20)

                    Text(tool.shortcutKey)
                        .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : Color.secondary.opacity(0.75))
                        .offset(x: 5, y: -3)
                }

                Text(tool.title)
                    .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tool.tooltip)
    }
}

private struct EditorActionIconButton: View {
    let symbolName: String
    let tooltip: String
    let isDisabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbolName)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isDisabled ? Color.secondary.opacity(0.35) : Color.primary)
                .frame(width: 30, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .help(tooltip)
    }
}

private struct BackdropSwatchButton: View {
    let style: ScreenshotBackdropStyle
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                ZStack {
                    if style == .none {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.6), lineWidth: 1.2)
                            .frame(width: 13, height: 13)
                    } else {
                        Circle()
                            .fill(style.swiftUIGradient)
                            .frame(width: 13, height: 13)
                    }
                }

                Text(style.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.22) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(
                        isSelected ? Color.accentColor : Color.clear,
                        lineWidth: 1.2
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("画布美化衬底：\(style.title)")
    }
}

private struct EditorFooterButton: View {
    let symbolName: String
    let title: String
    let isPrimary: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: symbolName)
                    .font(.system(size: 12, weight: .semibold))
                Text(title)
                    .font(.system(size: 12.5, weight: isPrimary ? .semibold : .medium))
            }
            .foregroundStyle(isPrimary ? Color.white : Color.primary)
            .padding(.horizontal, isPrimary ? 15 : 12)
            .padding(.vertical, 7.5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(
                        isPrimary
                            ? Color.accentColor
                            : Color.primary.opacity(0.09)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(
                        isPrimary ? Color.white.opacity(0.28) : Color.white.opacity(0.12),
                        lineWidth: 0.8
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
