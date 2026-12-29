import ApplicationServices
import CoreGraphics
import Foundation

enum AXAttributeReader {
    static func copyElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }
        return (value as! AXUIElement)
    }

    static func copyElementArray(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = value as? [AXUIElement]
        else {
            return nil
        }
        return array
    }

    static func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    static func copyBool(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else {
            return nil
        }
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber { return n.boolValue }
        return nil
    }

    static func copyURL(_ element: AXUIElement, attribute: String) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else {
            return nil
        }
        if CFGetTypeID(value) == CFURLGetTypeID() {
            return (value as! CFURL) as URL
        }
        if let str = value as? String {
            return URL(string: str) ?? URL(fileURLWithPath: str)
        }
        return nil
    }

    static func copyIsApplicationRunning(_ element: AXUIElement) -> Bool {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(element, "AXIsApplicationRunning" as CFString, &value) {
        case .success:
            if let b = value as? Bool { return b }
            if let n = value as? NSNumber { return n.boolValue }
            return true
        case .noValue, .attributeUnsupported:
            return true
        default:
            return false
        }
    }

    static func copyPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
        copyAXValue(element, attribute: attribute, type: .cgPoint, initial: CGPoint.zero)
    }

    static func copySize(_ element: AXUIElement, attribute: String) -> CGSize? {
        copyAXValue(element, attribute: attribute, type: .cgSize, initial: CGSize.zero)
    }

    private static func copyAXValue<T>(
        _ element: AXUIElement,
        attribute: String,
        type: AXValueType,
        initial: T
    ) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == type else { return nil }
        var result = initial
        guard AXValueGetValue(axValue, type, &result) else { return nil }
        return result
    }

    static func windowCandidates(for appElement: AXUIElement) -> [AXUIElement] {
        var candidates: [AXUIElement] = []
        if let windows = copyElementArray(appElement, attribute: kAXWindowsAttribute as String) {
            candidates.append(contentsOf: windows)
        }
        for attr in [kAXMainWindowAttribute as String, kAXFocusedWindowAttribute as String] {
            if let extra = copyElement(appElement, attribute: attr),
               !candidates.contains(where: { CFEqual($0, extra) }) {
                candidates.append(extra)
            }
        }
        return candidates
    }
}
