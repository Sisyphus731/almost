import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import almost
@Suite("Dock Window Enumeration, Merging & Filtering Tests")
struct DockWindowEnumerationTests {

    // MARK: - 2. Multi-Window Enumeration, Filtering & Minimized Window Inclusion

    @Test("DockWindowEnumerator merges CGWindowList and AXWindows including active, other-Space, minimized, and fullscreen windows")
    func windowEnumerationMergingAndFiltering() {
        let targetPID: pid_t = 550
        let cgWindows: [RawCGWindowDescriptor] = [
            // 1. Standard active-space window
            RawCGWindowDescriptor(
                windowID: 10,
                ownerPID: targetPID,
                ownerName: "Xcode",
                title: "almost — Package.swift",
                layer: 0,
                bounds: CGRect(x: 100, y: 80, width: 1280, height: 800),
                alpha: 1.0,
                isOnScreen: true
            ),
            // 2. Other-Space standard window (isOnScreen == false, present in .optionAll)
            RawCGWindowDescriptor(
                windowID: 11,
                ownerPID: targetPID,
                ownerName: "Xcode",
                title: "almost — CleanModeController.swift",
                layer: 0,
                bounds: CGRect(x: 140, y: 100, width: 1200, height: 760),
                alpha: 1.0,
                isOnScreen: false,
                sharingState: 1
            ),
            // 3. Status bar / menu extra surface (layer == 25) -> must be filtered out!
            RawCGWindowDescriptor(
                windowID: 12,
                ownerPID: targetPID,
                ownerName: "Xcode",
                title: "StatusItem",
                layer: 25,
                bounds: CGRect(x: 1200, y: 0, width: 32, height: 22),
                alpha: 1.0,
                isOnScreen: true
            ),
            // 4. Invisible 0-alpha helper surface -> must be filtered out!
            RawCGWindowDescriptor(
                windowID: 13,
                ownerPID: targetPID,
                ownerName: "Xcode",
                title: "",
                layer: 0,
                bounds: CGRect(x: 0, y: 0, width: 500, height: 400),
                alpha: 0.0,
                isOnScreen: true
            ),
            // 5. Tiny 20x20 tooltip surface -> must be filtered out!
            RawCGWindowDescriptor(
                windowID: 14,
                ownerPID: targetPID,
                ownerName: "Xcode",
                title: "Tooltip",
                layer: 0,
                bounds: CGRect(x: 200, y: 200, width: 20, height: 20),
                alpha: 1.0,
                isOnScreen: true
            )
        ]

        let axWindows: [RawAXWindowDescriptor] = [
            // Matches CGWindow #10
            RawAXWindowDescriptor(
                windowID: 10,
                pid: targetPID,
                role: kAXWindowRole as String,
                subrole: kAXStandardWindowSubrole as String,
                title: "almost — Package.swift",
                axFrame: CGRect(x: 100, y: 80, width: 1280, height: 800),
                isMinimized: false,
                isFullscreen: false
            ),
            // Minimized window #15 (only reported via kAXWindowsAttribute with kAXMinimizedAttribute = true!)
            RawAXWindowDescriptor(
                windowID: 15,
                pid: targetPID,
                role: kAXWindowRole as String,
                subrole: kAXStandardWindowSubrole as String,
                title: "Simulator — iPhone 17 Pro",
                axFrame: CGRect(x: 300, y: 150, width: 420, height: 840),
                isMinimized: true,
                isFullscreen: false
            ),
            // Fullscreen window #16
            RawAXWindowDescriptor(
                windowID: 16,
                pid: targetPID,
                role: kAXWindowRole as String,
                subrole: kAXStandardWindowSubrole as String,
                title: "Documentation Viewer",
                axFrame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                isMinimized: false,
                isFullscreen: true
            )
        ]

        let merged = DockWindowEnumerator.mergeWindows(
            for: targetPID,
            appName: "Xcode",
            bundleIdentifier: "com.apple.dt.Xcode",
            cgWindows: cgWindows,
            axWindows: axWindows,
            primaryScreenHeight: 900
        )

        #expect(merged.count == 4)
        #expect(DockPreviewLayoutCalculator.windowCountSummaryText(count: merged.count) == "已开启 4 个窗口")

        let byID = Dictionary(uniqueKeysWithValues: merged.map { ($0.windowID, $0) })
        #expect(byID[10]?.spaceState == .activeSpace)
        #expect(byID[11]?.spaceState == .otherSpace)
        #expect(byID[15]?.isMinimized == true)
        #expect(byID[15]?.spaceState == .minimized)
        #expect(byID[16]?.isFullscreen == true)
        #expect(byID[16]?.spaceState == .fullscreen)

        // 6. Electron / QQ hidden preload BrowserWindow({ show: false }) windows (e.g. 800x600 & 720x640)
        // that appear in both CGWindowList (isOnScreen == false, isOnAnySpace == false) and kAXWindowsAttribute
        // (isMinimized == false) must be filtered out so only the 1 real window is shown!
        let qqPID: pid_t = 689
        let qqCG: [RawCGWindowDescriptor] = [
            RawCGWindowDescriptor(windowID: 12690, ownerPID: qqPID, ownerName: "QQ", title: "", layer: 0, bounds: CGRect(x: 628, y: 301, width: 800, height: 600), alpha: 1.0, isOnScreen: false, sharingState: 0, isOnAnySpace: false),
            RawCGWindowDescriptor(windowID: 221, ownerPID: qqPID, ownerName: "QQ", title: "", layer: 0, bounds: CGRect(x: 668, y: 335, width: 720, height: 640), alpha: 1.0, isOnScreen: false, sharingState: 0, isOnAnySpace: false),
            RawCGWindowDescriptor(windowID: 216, ownerPID: qqPID, ownerName: "QQ", title: "QQ", layer: 0, bounds: CGRect(x: 1028, y: 39, width: 1028, height: 1232), alpha: 1.0, isOnScreen: false, sharingState: 0, isOnAnySpace: true)
        ]
        let qqAX: [RawAXWindowDescriptor] = [
            RawAXWindowDescriptor(windowID: 12690, pid: qqPID, title: "QQ", axFrame: CGRect(x: 628, y: 301, width: 800, height: 600), isMinimized: false),
            RawAXWindowDescriptor(windowID: 221, pid: qqPID, title: "QQ", axFrame: CGRect(x: 668, y: 335, width: 720, height: 640), isMinimized: false),
            RawAXWindowDescriptor(windowID: 216, pid: qqPID, title: "QQ", axFrame: CGRect(x: 1028, y: 39, width: 1028, height: 1232), isMinimized: true)
        ]
        let qqMerged = DockWindowEnumerator.mergeWindows(
            for: qqPID,
            appName: "QQ",
            bundleIdentifier: "com.tencent.qq",
            cgWindows: qqCG,
            axWindows: qqAX,
            primaryScreenHeight: 1329
        )
        #expect(qqMerged.count == 1)
        #expect(qqMerged.first?.windowID == 216)
        #expect(qqMerged.first?.isMinimized == true)

        // 7. WeChat (280x380 login ghost with non-presentation tag 0x100080001), Excel (untitled backing window),
        // and Chrome (fullscreen toolbar strip 2056x115 with tag 0x8040401400c2080) must all be filtered out!
        let wechatPID: pid_t = 3565
        let wechatCG: [RawCGWindowDescriptor] = [
            RawCGWindowDescriptor(
                windowID: 526,
                ownerPID: wechatPID,
                ownerName: "微信",
                title: "微信",
                layer: 0,
                bounds: CGRect(x: 0, y: 39, width: 1028, height: 1233),
                alpha: 1.0,
                isOnScreen: false,
                sharingState: 1,
                isOnAnySpace: true,
                isOnActiveSpace: true,
                cgsTags: 0x0300_0001_0008_0001
            ),
            RawCGWindowDescriptor(
                windowID: 518,
                ownerPID: wechatPID,
                ownerName: "微信",
                title: "微信",
                layer: 0,
                bounds: CGRect(x: 888, y: 426, width: 280, height: 380),
                alpha: 1.0,
                isOnScreen: false,
                sharingState: 1,
                isOnAnySpace: true,
                isOnActiveSpace: true,
                cgsTags: 0x0000_0001_0008_0001
            )
        ]
        let wechatMerged = DockWindowEnumerator.mergeWindows(
            for: wechatPID,
            appName: "微信",
            bundleIdentifier: "com.tencent.xinWeChat",
            cgWindows: wechatCG,
            axWindows: [],
            primaryScreenHeight: 1329
        )
        #expect(wechatMerged.count == 1)
        #expect(wechatMerged.first?.windowID == 526)
        #expect(wechatMerged.first?.spaceState == .activeSpace)

        // 8. Microsoft Excel pooled closed workbook ("工作簿1", orderOut: isOnScreen == false, isOrderedIn == false,
        // removed from AXWindows) MUST be filtered out both when another window ("打开新的和最近使用的文件") is open
        // AND when all Excel windows are closed!
        let excelPID: pid_t = 20129
        let excelOpenPickerCG = RawCGWindowDescriptor(
            windowID: 2480,
            ownerPID: excelPID,
            ownerName: "Microsoft Excel",
            title: "打开新的和最近使用的文件",
            layer: 0,
            bounds: CGRect(x: 0, y: 39, width: 2056, height: 1229),
            alpha: 1.0,
            isOnScreen: true,
            sharingState: 1,
            isOnAnySpace: true,
            isOnActiveSpace: true,
            isOrderedIn: true,
            cgsTags: 0x0300_0001_0048_2401
        )
        let excelClosedWorkbookCG = RawCGWindowDescriptor(
            windowID: 2466,
            ownerPID: excelPID,
            ownerName: "Microsoft Excel",
            title: "工作簿1",
            layer: 0,
            bounds: CGRect(x: 325, y: 216, width: 1405, height: 868),
            alpha: 1.0,
            isOnScreen: false,
            sharingState: 1,
            isOnAnySpace: true,
            isOnActiveSpace: true,
            isOrderedIn: false,
            cgsTags: 0x0300_0001_0048_0001
        )
        let excelEmptyBackingCG = RawCGWindowDescriptor(
            windowID: 2472,
            ownerPID: excelPID,
            ownerName: "Microsoft Excel",
            title: "",
            layer: 0,
            bounds: CGRect(x: 0, y: 39, width: 2056, height: 1229),
            alpha: 1.0,
            isOnScreen: false,
            sharingState: 1,
            isOnAnySpace: true,
            isOnActiveSpace: true,
            isOrderedIn: false,
            cgsTags: 0x0300_0001_0048_0001
        )
        let excelClosedOtherSpaceCG = RawCGWindowDescriptor(
            windowID: 2468,
            ownerPID: excelPID,
            ownerName: "Microsoft Excel",
            title: "工作簿2",
            layer: 0,
            bounds: CGRect(x: 200, y: 180, width: 1405, height: 868),
            alpha: 1.0,
            isOnScreen: false,
            sharingState: 1,
            isOnAnySpace: true,
            isOnActiveSpace: false,
            isOrderedIn: false,
            cgsTags: 0x0300_0001_0048_0001
        )
        let excelAXWithPicker: [RawAXWindowDescriptor] = [
            RawAXWindowDescriptor(
                windowID: 2480,
                pid: excelPID,
                role: kAXWindowRole as String,
                subrole: kAXDialogSubrole as String,
                title: "打开新的和最近使用的文件",
                axFrame: CGRect(x: 0, y: 39, width: 2056, height: 1229),
                isMinimized: false,
                isFullscreen: false
            )
        ]

        let excelWithOneOpen = DockWindowEnumerator.mergeWindows(
            for: excelPID,
            appName: "Microsoft Excel",
            bundleIdentifier: "com.microsoft.Excel",
            cgWindows: [excelOpenPickerCG, excelClosedWorkbookCG, excelEmptyBackingCG, excelClosedOtherSpaceCG],
            axWindows: excelAXWithPicker,
            primaryScreenHeight: 1329
        )
        #expect(excelWithOneOpen.count == 1)
        #expect(excelWithOneOpen.first?.windowID == 2480)
        #expect(excelWithOneOpen.first?.title == "打开新的和最近使用的文件")

        let excelAllClosed = DockWindowEnumerator.mergeWindows(
            for: excelPID,
            appName: "Microsoft Excel",
            bundleIdentifier: "com.microsoft.Excel",
            cgWindows: [excelClosedWorkbookCG, excelEmptyBackingCG, excelClosedOtherSpaceCG],
            axWindows: [],
            primaryScreenHeight: 1329
        )
        #expect(excelAllClosed.isEmpty)
    }

}
