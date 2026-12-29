import Combine
import CoreGraphics
import Foundation

// MARK: - 8. Screenshot Annotation Editor State Machine (Undo / Redo / Selection / Counter)

public final class ScreenshotEditorModel: ObservableObject {
    @Published public var selectedTool: ScreenshotAnnotationTool {
        didSet {
            if selectedTool != .select {
                selectedItemID = nil
            }
        }
    }

    @Published public var selectedColor: ScreenshotPaletteColor {
        didSet {
            if let id = selectedItemID,
               let idx = items.firstIndex(where: { $0.id == id }),
               items[idx].color != selectedColor {
                recordUndoSnapshot()
                items[idx].color = selectedColor
            }
        }
    }

    @Published public var strokePreset: ScreenshotStrokeWidthPreset {
        didSet {
            if let id = selectedItemID,
               let idx = items.firstIndex(where: { $0.id == id }) {
                recordUndoSnapshot()
                items[idx].strokeWidth = strokePreset.strokePoints
                items[idx].mosaicBlockSize = strokePreset.mosaicBlockSize
            }
        }
    }

    @Published public var backdropStyle: ScreenshotBackdropStyle
    @Published public private(set) var items: [ScreenshotAnnotationItem] = []
    @Published public var selectedItemID: UUID?
    @Published public private(set) var nextCounterValue: Int = 1
    @Published public var activeDraftItem: ScreenshotAnnotationItem?
    @Published public var pendingTextDraft: String = ""
    @Published public var pendingTextAnchor: CGPoint?
    @Published public var statusBannerMessage: String?

    private var undoStack: [[ScreenshotAnnotationItem]] = []
    private var redoStack: [[ScreenshotAnnotationItem]] = []

    public init(
        initialTool: ScreenshotAnnotationTool = .rectangle,
        initialColor: ScreenshotPaletteColor = .emeraldGreen,
        initialStrokePreset: ScreenshotStrokeWidthPreset = .regular,
        initialBackdrop: ScreenshotBackdropStyle = .none,
        initialItems: [ScreenshotAnnotationItem] = []
    ) {
        self.selectedTool = initialTool
        self.selectedColor = initialColor
        self.strokePreset = initialStrokePreset
        self.backdropStyle = initialBackdrop
        self.items = initialItems
    }

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public var selectedItem: ScreenshotAnnotationItem? {
        guard let selectedItemID else { return nil }
        return items.first { $0.id == selectedItemID }
    }

    // MARK: - Tool Selection & Keyboard Digits (`1`~`9`, `0`)

    @discardableResult
    public func selectTool(forDigitKey key: String) -> Bool {
        guard let tool = ScreenshotAnnotationTool.tool(forDigitKey: key) else {
            return false
        }
        selectedTool = tool
        return true
    }

    // MARK: - Adding & Manipulating Annotations

    public func addItem(_ item: ScreenshotAnnotationItem) {
        guard item.hasMeaningfulGeometry else { return }
        recordUndoSnapshot()
        items.append(item)
        selectedItemID = item.id
        if item.tool == .counter {
            nextCounterValue = max(nextCounterValue, item.counterNumber + 1)
        }
    }

    @discardableResult
    public func addCounter(at point: CGPoint) -> ScreenshotAnnotationItem {
        let number = nextCounterValue
        let item = ScreenshotAnnotationItem(
            tool: .counter,
            startPoint: point,
            endPoint: point,
            counterNumber: number,
            color: selectedColor,
            strokeWidth: strokePreset.strokePoints
        )
        recordUndoSnapshot()
        items.append(item)
        selectedItemID = item.id
        nextCounterValue = number + 1
        return item
    }

    public func resetCounter() {
        nextCounterValue = 1
    }

    @discardableResult
    public func addText(_ text: String, at point: CGPoint, isFilledCapsule: Bool = true) -> ScreenshotAnnotationItem? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let item = ScreenshotAnnotationItem(
            tool: .text,
            startPoint: point,
            endPoint: point,
            text: trimmed,
            color: selectedColor,
            strokeWidth: strokePreset.strokePoints,
            isFilledCapsuleText: isFilledCapsule
        )
        recordUndoSnapshot()
        items.append(item)
        selectedItemID = item.id
        return item
    }

    @discardableResult
    public func selectItem(at point: CGPoint, tolerance: CGFloat = 10.0) -> ScreenshotAnnotationItem? {
        if let hit = items.reversed().first(where: { $0.hitTest(point: point, tolerance: tolerance) }) {
            selectedItemID = hit.id
            return hit
        }
        selectedItemID = nil
        return nil
    }

    public func translateItem(id: UUID, by delta: CGSize, recordUndo: Bool = true) {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        if recordUndo {
            recordUndoSnapshot()
        }
        items[idx] = items[idx].translated(by: delta)
    }

    @discardableResult
    public func deleteSelectedItem() -> Bool {
        guard let id = selectedItemID else { return false }
        return deleteItem(id: id)
    }

    @discardableResult
    public func deleteItem(id: UUID) -> Bool {
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return false }
        recordUndoSnapshot()
        items.remove(at: idx)
        if selectedItemID == id {
            selectedItemID = nil
        }
        return true
    }

    public func clearAll() {
        guard !items.isEmpty else { return }
        recordUndoSnapshot()
        items.removeAll()
        selectedItemID = nil
        nextCounterValue = 1
    }

    // MARK: - Undo & Redo (`⌘Z` / `⌘⇧Z`)

    public func undo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(items)
        items = previous
        if let selectedItemID, !items.contains(where: { $0.id == selectedItemID }) {
            self.selectedItemID = nil
        }
        recalculateNextCounterValue()
    }

    public func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(items)
        items = next
        recalculateNextCounterValue()
    }

    private func recordUndoSnapshot() {
        undoStack.append(items)
        redoStack.removeAll()
    }

    private func recalculateNextCounterValue() {
        let maxCounter = items
            .filter { $0.tool == .counter }
            .map(\.counterNumber)
            .max() ?? 0
        nextCounterValue = maxCounter + 1
    }
}
