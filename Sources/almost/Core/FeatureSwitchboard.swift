import Combine
import Foundation
import ServiceManagement

/// Unified lifecycle orchestrator that routes every module switch change in `FeatureToggles`
/// to `CleanModeController`, `DockPreviewController`, and `SystemMonitorService`.
///
/// Architectural guarantees:
/// 1. **Zero Background Residue**: Disabling any feature module immediately stops its timers,
///    event monitors, async capture tasks, and hardware sensor handles.
/// 2. **Strict Clean Mode Separation**: Enabling `isCleanModeFeatureEnabled` only enables the
///    Clean Mode module entry points and shortcuts; it **NEVER** auto-engages the black-screen lock.
public final class FeatureSwitchboard: ObservableObject {
    public static let shared = FeatureSwitchboard()

    public let featureToggles: FeatureToggles
    public let cleanModeController: CleanModeController
    public let dockPreviewController: DockPreviewController
    public let systemMonitorService: SystemMonitorService
    public let screenshotController: ScreenshotController

    private var cancellables = Set<AnyCancellable>()

    public init(
        featureToggles: FeatureToggles = .shared,
        cleanModeController: CleanModeController = .shared,
        dockPreviewController: DockPreviewController = .shared,
        systemMonitorService: SystemMonitorService = .shared,
        screenshotController: ScreenshotController = .shared,
        autoBind: Bool = true
    ) {
        self.featureToggles = featureToggles
        self.cleanModeController = cleanModeController
        self.dockPreviewController = dockPreviewController
        self.systemMonitorService = systemMonitorService
        self.screenshotController = screenshotController

        if autoBind {
            bindToggles()
        }
    }

    // MARK: - Reactive Bindings

    private func bind(_ publisher: Published<Bool>.Publisher, apply: @escaping (FeatureSwitchboard, Bool) -> Void) {
        publisher
            .removeDuplicates()
            .sink { [weak self] enabled in
                guard let self else { return }
                apply(self, enabled)
            }
            .store(in: &cancellables)
    }

    private func bindToggles() {
        bind(featureToggles.$isCleanModeFeatureEnabled) { $0.applyCleanModeModuleState(enabled: $1) }
        bind(featureToggles.$isDockPreviewEnabled) { $0.applyDockPreviewState(enabled: $1) }
        bind(featureToggles.$isDockHoverTriggerEnabled) { $0.applyDockHoverTrigger(enabled: $1) }
        bind(featureToggles.$isSystemMonitorEnabled) { $0.applySystemMonitorState(enabled: $1) }
        bind(featureToggles.$isScreenshotEnabled) { $0.applyScreenshotState(enabled: $1) }
    }

    // MARK: - Explicit Switchboard Operations

    public func syncAllServices() {
        cleanModeController.disengage()
        featureToggles.disengageCleanMode()

        applyCleanModeModuleState(enabled: featureToggles.isCleanModeFeatureEnabled)
        applyDockPreviewState(enabled: featureToggles.isDockPreviewEnabled)
        applySystemMonitorState(enabled: featureToggles.isSystemMonitorEnabled)
        applyScreenshotState(enabled: featureToggles.isScreenshotEnabled)
    }

    public func shutdownAllServices() {
        cleanModeController.disengage()
        dockPreviewController.stop()
        systemMonitorService.stopMonitoring()
        screenshotController.stop()
    }

    private func setToggle(
        _ keyPath: ReferenceWritableKeyPath<FeatureToggles, Bool>,
        to enabled: Bool,
        apply: (Bool) -> Void
    ) {
        if featureToggles[keyPath: keyPath] != enabled {
            featureToggles[keyPath: keyPath] = enabled
        }
        apply(enabled)
    }

    public func setCleanModeModuleEnabled(_ enabled: Bool) {
        setToggle(\.isCleanModeFeatureEnabled, to: enabled, apply: applyCleanModeModuleState)
    }

    public func setDockPreviewEnabled(_ enabled: Bool) {
        setToggle(\.isDockPreviewEnabled, to: enabled, apply: applyDockPreviewState)
    }

    public func setDockHoverTriggerEnabled(_ enabled: Bool) {
        setToggle(\.isDockHoverTriggerEnabled, to: enabled, apply: applyDockHoverTrigger)
    }

    public func setSystemMonitorEnabled(_ enabled: Bool) {
        setToggle(\.isSystemMonitorEnabled, to: enabled, apply: applySystemMonitorState)
    }

    public func setScreenshotEnabled(_ enabled: Bool) {
        setToggle(\.isScreenshotEnabled, to: enabled, apply: applyScreenshotState)
    }

    // MARK: - Internal Service Routing

    private func applyDockHoverTrigger(enabled: Bool) {
        dockPreviewController.hoverMonitor.isHoverTriggerEnabled = enabled
        if !enabled, case .singleAppHover = dockPreviewController.displayMode {
            dockPreviewController.hidePanel()
        }
    }

    private func applyCleanModeModuleState(enabled: Bool) {
        if !enabled {
            if cleanModeController.isActive {
                cleanModeController.disengage()
            }
            if featureToggles.isCleanModeEngaged {
                featureToggles.disengageCleanMode()
            }
        }
        // Note: When `enabled == true`, we strictly do NOT call `cleanModeController.engage()`.
        // Clean Mode must only be entered via an explicit user click on "立即进入清洁模式".
    }

    private func applyDockPreviewState(enabled: Bool) {
        if enabled {
            dockPreviewController.hoverMonitor.isHoverTriggerEnabled = featureToggles.isDockHoverTriggerEnabled
            dockPreviewController.start()
        } else {
            dockPreviewController.stop()
        }
    }

    private func applySystemMonitorState(enabled: Bool) {
        if enabled {
            systemMonitorService.startMonitoring()
        } else {
            systemMonitorService.stopMonitoring()
        }
    }

    private func applyScreenshotState(enabled: Bool) {
        if enabled {
            screenshotController.start()
        } else {
            screenshotController.stop()
        }
    }
}

// MARK: - Launch at Login Manager (SMAppService.mainApp)

public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()

    @Published public private(set) var isEnabled: Bool = false
    @Published public private(set) var statusDescription: String = "未开启"

    private let customStatusReader: (() -> SMAppService.Status)?
    private let customRegistrar: ((Bool) throws -> Void)?

    public init(
        customStatusReader: (() -> SMAppService.Status)? = nil,
        customRegistrar: ((Bool) throws -> Void)? = nil
    ) {
        self.customStatusReader = customStatusReader
        self.customRegistrar = customRegistrar
        refreshStatus()
    }

    public func refreshStatus() {
        let status = customStatusReader?() ?? SMAppService.mainApp.status
        switch status {
        case .enabled:
            isEnabled = true
            statusDescription = "已启用登录时自动启动"
        case .requiresApproval:
            isEnabled = false
            statusDescription = "需在「系统设置 → 通用 → 登录项」中允许后台运行"
        case .notFound:
            isEnabled = false
            statusDescription = "安装至 /Applications/almost.app 后即可生效"
        case .notRegistered:
            isEnabled = false
            statusDescription = "未开启登录自启"
        @unknown default:
            isEnabled = false
            statusDescription = "未开启登录自启"
        }
    }

    @discardableResult
    public func setLaunchAtLogin(_ enabled: Bool) -> Bool {
        do {
            if let customRegistrar {
                try customRegistrar(enabled)
            } else if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshStatus()
            if customRegistrar != nil {
                isEnabled = enabled
                statusDescription = enabled ? "已启用登录时自动启动" : "未开启登录自启"
            }
            return true
        } catch {
            refreshStatus()
            statusDescription = "登录项注册提示：请从 /Applications/almost.app 启动后开启"
            return false
        }
    }
}
