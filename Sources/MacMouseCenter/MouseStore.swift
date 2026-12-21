import Foundation
import AppKit
import IOKit
import IOKit.hid
import MacMouseCore
import MacMouseSystem

final class MouseStore: ObservableObject {
    @Published var scanResult: ScanResult?
    @Published var isScanning = false
    @Published var refreshInterval: Int = 10 {
        didSet { restartTimer() }
    }
    @Published var selectedDeviceID: String?
    @Published var showModelsSheet = false
    @Published var currentSettings: MouseSettings?
    @Published var systemSettings: SystemMouseSettings = SystemMousePrefs.read()
    @Published var systemKeyboardSettings: SystemKeyboardSettings = SystemKeyboardPrefs.readSystem()
    @Published var preferences: AppPreferences = AppPreferencesStore.load()
    @Published var batteryHistoryByKey: [String: [BatterySample]] = BatteryHistoryStore.loadAll()
    @Published var isAccessibilityTrusted: Bool = MouseEventEngine.isAccessibilityTrusted()
    @Published var isEventEngineRunning: Bool = false
    @Published var settingsLoadedForDeviceID: String?
    @Published var isLoadingSettings = false
    @Published var isApplyingSetting = false
    @Published var statusToast: String?
    @Published var toastIsError: Bool = false
    @Published var diffStage: DiffStage = .idle
    @Published var diffResult: CaptureDiffResult?
    @Published var baselinePackets: [CapturedPacket] = []
    @Published var expandedDevices: Set<String> = []
    @Published var lastProbes: [ProbeAttempt] = []
    @Published var customRuleCount: Int = 0
    @Published var launchAtLogin: Bool = false
    @Published var hasInputMonitoring: Bool = false
    @Published var isWindowVisible: Bool = true
    @Published var languageRevision: Int = 0

    private static let launchAgentLabel = "io.github.whitecatna.mac-mouse-center"
    private static let legacyLaunchAgentLabel = "local.xiaomi.mousebar"
    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }
    private static var legacyLaunchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(legacyLaunchAgentLabel).plist")
    }

    enum DiffStage: Equatable {
        case idle
        case capturingBaseline
        case waitingAction
        case capturingAfter
        case done
    }

    var onStatusBarUpdate: ((ScanResult?) -> Void)?

    private var timer: Timer?
    private var notifyPort: IONotificationPortRef?
    private var matchIter: io_iterator_t = 0
    private var removeIter: io_iterator_t = 0
    private var lastAppliedProfileKey: String?
    private var appliedKeyboardKeys: Set<String> = []
    private var isSystemSleeping: Bool = false
    private var powerObservers: [NSObjectProtocol] = []

    var effectiveRefreshInterval: Int {
        if !isWindowVisible && preferences.ecoPollingEnabled {
            return max(refreshInterval * 3, 30)
        }
        return max(3, refreshInterval)
    }

    func effectiveCategory(for dev: DeviceReport) -> DeviceCategory {
        guard dev.isComboReceiver else { return dev.category }
        let key = Self.profileKey(for: dev)
        return preferences.comboRoleByDeviceKey[key] ?? dev.category
    }

    func setComboRole(_ role: DeviceCategory, for dev: DeviceReport) {
        guard dev.isComboReceiver else { return }
        let key = Self.profileKey(for: dev)
        var next = preferences
        next.comboRoleByDeviceKey[key] = role
        preferences = next
        AppPreferencesStore.save(next)
        onStatusBarUpdate?(scanResult)
        let roleName = role == .keyboard ? L10n.t("键盘面板", "Keyboard Panel") : L10n.t("鼠标面板", "Mouse Panel")
        showToast(L10n.t("已切换「\(dev.displayName)」至\(roleName)", "Switched \(dev.displayName) to \(roleName)"), isError: false)
    }

    func setLanguage(_ lang: AppLanguage) {
        var next = preferences
        next.language = lang
        preferences = next
        L10n.language = lang
        AppPreferencesStore.save(next)
        languageRevision += 1
        onStatusBarUpdate?(scanResult)
        showToast(L10n.t("界面语言已切换为：\(lang.displayName)", "Language switched to \(lang.displayName)"), isError: false)
    }

    func setEcoPollingEnabled(_ enabled: Bool) {
        var next = preferences
        next.ecoPollingEnabled = enabled
        preferences = next
        AppPreferencesStore.save(next)
        restartTimer()
        showToast(
            enabled
                ? L10n.t("已开启后台自适应省电轮询（关闭窗口自动降至 30s+）", "Adaptive eco polling enabled (30s+ when hidden)")
                : L10n.t("已关闭后台省电轮询（始终按设定间隔刷新）", "Adaptive eco polling disabled"),
            isError: false
        )
    }

    func setWindowVisible(_ visible: Bool) {
        guard isWindowVisible != visible else { return }
        isWindowVisible = visible
        restartTimer()
    }

    func addExcludedApp(bundleID: String, displayName: String? = nil) {
        let cleaned = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        if preferences.eventEnhancement.isAppExcluded(cleaned) {
            showToast(L10n.t("该应用已在排除清单中", "App is already excluded"), isError: false)
            return
        }
        updateEventEnhancement(
            { $0.excludedAppBundleIDs.append(cleaned) },
            feedback: L10n.t("已排除「\(displayName ?? cleaned)」（滚轮/侧键在该应用内直通）", "Excluded \(displayName ?? cleaned)")
        )
    }

    func removeExcludedApp(bundleID: String) {
        updateEventEnhancement(
            { $0.excludedAppBundleIDs.removeAll { $0.lowercased() == bundleID.lowercased() } },
            feedback: L10n.t("已从排除清单移除 \(bundleID)", "Removed \(bundleID) from exclusions")
        )
    }

    func runningUserApps() -> [(name: String, bundleID: String)] {
        let selfID = Bundle.main.bundleIdentifier?.lowercased()
        var seen = Set<String>()
        var out: [(name: String, bundleID: String)] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let bid = app.bundleIdentifier, !bid.isEmpty else { continue }
            let lower = bid.lowercased()
            if lower == selfID || seen.contains(lower) { continue }
            seen.insert(lower)
            out.append((app.localizedName ?? bid, bid))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func deviceID(for dev: DeviceReport) -> String {
        if dev.vid == 0 && dev.pid == 0 {
            let tail = dev.serialNumber ?? dev.displayName
            return "ble:\(dev.locationID ?? 0):\(tail)"
        }
        return "\(dev.vid):\(dev.pid):\(dev.locationID ?? 0)"
    }

    static func profileKey(for dev: DeviceReport) -> String {
        BatteryHistoryStore.deviceKey(vid: dev.vid, pid: dev.pid, fallbackID: dev.serialNumber ?? dev.displayName)
    }

    var activeDevice: DeviceReport? {
        guard let devices = scanResult?.devices, !devices.isEmpty else { return nil }
        if let sel = selectedDeviceID,
           let match = devices.first(where: { Self.deviceID(for: $0) == sel }) {
            return match
        }
        return devices.first(where: { $0.supportsSettingsEdit && $0.battery?.percent != nil })
            ?? devices.first(where: { $0.battery?.percent != nil })
            ?? devices.first(where: \.supportsSettingsEdit)
            ?? devices.first
    }

    var activeDeviceBatteryHistory: [BatterySample] {
        guard let dev = activeDevice else { return [] }
        return batteryHistoryByKey[Self.profileKey(for: dev)] ?? []
    }

    var activeDeviceRuntimeEstimate: RuntimeEstimate? {
        guard let dev = activeDevice, let batt = dev.battery, let pct = batt.percent else { return nil }
        let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)
        let hz = (dev.supportsSettingsEdit ? currentSettings?.pollingRateHz : nil)
            ?? dev.currentPollingRateHz
            ?? dev.interfaces.compactMap(\.pollingRateHz).max()
        return BatteryHistoryStore.estimateRuntime(
            currentPercent: pct,
            isCharging: isCharging,
            pollingRateHz: hz,
            samples: activeDeviceBatteryHistory
        )
    }

    init() {
        L10n.language = preferences.language
        customRuleCount = CustomProtocolStore.load().filter(\.isEnabled).count
        // Smoothly migrate legacy LaunchAgent if present
        if !FileManager.default.fileExists(atPath: Self.launchAgentURL.path),
           FileManager.default.fileExists(atPath: Self.legacyLaunchAgentURL.path) {
            try? FileManager.default.removeItem(at: Self.legacyLaunchAgentURL)
            writeLaunchAgentPlist()
        }
        launchAtLogin = FileManager.default.fileExists(atPath: Self.launchAgentURL.path)
        hasInputMonitoring = SystemScanner.hasInputMonitoringAccess()
        syncEventEngine(promptIfNeeded: false)
        setupHotplugMonitor()
        setupSleepWakeRecovery()
        restartTimer()
        refresh()
    }

    deinit {
        timer?.invalidate()
        for obs in powerObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(obs)
        }
        MouseEventEngine.shared.stop()
        if matchIter != 0 { IOObjectRelease(matchIter) }
        if removeIter != 0 { IOObjectRelease(removeIter) }
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
        }
    }

    private func setupSleepWakeRecovery() {
        let nc = NSWorkspace.shared.notificationCenter
        let sleepObs = nc.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.isSystemSleeping = true
            self.timer?.invalidate()
            self.timer = nil
        }
        let wakeHandler: (Notification) -> Void = { [weak self] _ in
            guard let self else { return }
            self.isSystemSleeping = false
            // Self-heal CGEventTap + re-apply kernel hidutil keyboard mappings + re-verify mouse profile
            _ = MouseEventEngine.shared.recoverAfterWake()
            self.isEventEngineRunning = MouseEventEngine.shared.isRunning
            self.appliedKeyboardKeys.removeAll()
            self.lastAppliedProfileKey = nil
            self.restartTimer()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self else { return }
                _ = MouseEventEngine.shared.recoverAfterWake()
                self.isEventEngineRunning = MouseEventEngine.shared.isRunning
                self.refresh(alsoReloadSettings: true)
            }
        }
        let wakeObs = nc.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main, using: wakeHandler)
        let screenWakeObs = nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: wakeHandler)
        powerObservers = [sleepObs, wakeObs, screenWakeObs]
    }

    func selectDevice(_ dev: DeviceReport) {
        let id = Self.deviceID(for: dev)
        guard selectedDeviceID != id else { return }
        selectedDeviceID = id
        currentSettings = nil
        settingsLoadedForDeviceID = nil
        applySavedFeelProfileIfNeeded(for: dev, showNotice: true)
        if dev.supportsSettingsEdit {
            reloadSettings(for: dev)
        }
    }

    // MARK: - Event Enhancement Engine (Wheel Reverse, Smooth Scroll, Button Remap)

    func refreshAccessibilityState() {
        isAccessibilityTrusted = MouseEventEngine.isAccessibilityTrusted()
        syncEventEngine(promptIfNeeded: false)
    }

    func requestAccessibilityPermission() {
        _ = MouseEventEngine.promptAccessibilityAccess()
        isAccessibilityTrusted = MouseEventEngine.isAccessibilityTrusted()
        if !isAccessibilityTrusted {
            showToast("请在系统设置 → 隐私与安全性 → 辅助功能 中勾选「鼠标控制台」", isError: false)
        } else {
            syncEventEngine(promptIfNeeded: false)
            showToast("辅助功能已授权，滚轮与侧键增强已启动", isError: false)
        }
    }

    func updateEventEnhancement(_ mutate: (inout EventEnhancementSettings) -> Void, feedback: String) {
        var next = preferences
        mutate(&next.eventEnhancement)
        preferences = next
        AppPreferencesStore.save(next)
        let ok = syncEventEngine(promptIfNeeded: next.eventEnhancement.requiresEventTap)
        if ok {
            showToast(feedback, isError: false)
        } else {
            showToast("设置已保存；授权「辅助功能」后立即生效", isError: false)
        }
    }

    @discardableResult
    private func syncEventEngine(promptIfNeeded: Bool) -> Bool {
        isAccessibilityTrusted = MouseEventEngine.isAccessibilityTrusted()
        let enh = preferences.eventEnhancement
        if enh.requiresEventTap && !isAccessibilityTrusted && promptIfNeeded {
            _ = MouseEventEngine.promptAccessibilityAccess()
            isAccessibilityTrusted = MouseEventEngine.isAccessibilityTrusted()
        }
        let ok = MouseEventEngine.shared.configure(enh)
        isEventEngineRunning = MouseEventEngine.shared.isRunning
        return ok
    }

    // MARK: - Notification Preferences

    func updateNotificationSettings(_ mutate: (inout NotificationSettings) -> Void, feedback: String) {
        var next = preferences
        mutate(&next.notifications)
        preferences = next
        AppPreferencesStore.save(next)
        if next.notifications.lowBatteryEnabled || next.notifications.fullChargeEnabled {
            BatteryNotificationManager.shared.requestAuthorizationIfNeeded()
        }
        showToast(feedback, isError: false)
    }

    // MARK: - Per-Mouse System Feel Profiles

    func setPerMouseProfilesEnabled(_ enabled: Bool) {
        var next = preferences
        next.perMouseProfilesEnabled = enabled
        preferences = next
        AppPreferencesStore.save(next)
        if enabled, let dev = activeDevice, dev.category == .mouse {
            saveCurrentFeelToDevice(dev)
        }
        showToast(enabled ? "已开启多鼠标独立手感记忆" : "已关闭多鼠标独立记忆（改用全局手感）", isError: false)
    }

    private func saveCurrentFeelToDevice(_ dev: DeviceReport) {
        guard preferences.perMouseProfilesEnabled, dev.category == .mouse else { return }
        let key = Self.profileKey(for: dev)
        var next = preferences
        next.profilesByDeviceKey[key] = systemSettings
        preferences = next
        AppPreferencesStore.save(next)
        lastAppliedProfileKey = key
    }

    private func applySavedFeelProfileIfNeeded(for dev: DeviceReport, showNotice: Bool) {
        guard preferences.perMouseProfilesEnabled, dev.category == .mouse else { return }
        let key = Self.profileKey(for: dev)
        guard lastAppliedProfileKey != key else { return }
        lastAppliedProfileKey = key
        guard let saved = preferences.profilesByDeviceKey[key] else {
            // Initialize this mouse's profile from current live system feel
            saveCurrentFeelToDevice(dev)
            return
        }
        applyFullSystemFeel(saved)
        if showNotice {
            showToast("已套用「\(dev.displayName)」专属手感配置", isError: false)
        }
    }

    private func applyFullSystemFeel(_ s: SystemMouseSettings) {
        _ = SystemMousePrefs.setDisableAcceleration(s.disableAcceleration, fallbackSpeed: s.trackingSpeed)
        _ = SystemMousePrefs.setScrollSpeed(s.scrollSpeed)
        _ = SystemMousePrefs.setDoubleClickInterval(s.doubleClickInterval)
        systemSettings = SystemMousePrefs.setSwapLeftRightButtons(s.swapLeftRightButtons)
    }

    // MARK: - Scan & Hardware Sync

    func requestInputMonitoring() {
        _ = SystemScanner.requestInputMonitoringAccess()
        hasInputMonitoring = SystemScanner.hasInputMonitoringAccess()
        if !hasInputMonitoring {
            showToast("请在系统设置 → 隐私与安全性 → 输入监控 中勾选本应用", isError: false)
        }
    }

    func refresh(includeExperimentalProbe: Bool = false, alsoReloadSettings: Bool = false) {
        guard !isScanning else { return }
        isScanning = true
        customRuleCount = CustomProtocolStore.load().filter(\.isEnabled).count
        hasInputMonitoring = SystemScanner.hasInputMonitoringAccess()
        isAccessibilityTrusted = MouseEventEngine.isAccessibilityTrusted()
        if preferences.eventEnhancement.requiresEventTap && isAccessibilityTrusted && !MouseEventEngine.shared.isRunning {
            _ = syncEventEngine(promptIfNeeded: false)
        }
        systemSettings = SystemMousePrefs.read()
        systemKeyboardSettings = SystemKeyboardPrefs.readSystem()

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = SystemScanner.scan(includeExperimentalProbe: includeExperimentalProbe)
            DispatchQueue.main.async {
                guard let self else { return }
                self.scanResult = res
                self.isScanning = false

                // Record battery samples & evaluate notifications
                var updatedHistory = self.batteryHistoryByKey
                for dev in res.devices {
                    if let batt = dev.battery, let pct = batt.percent {
                        let isCharging = (batt.chargeState == .charging || batt.chargeState == .full)
                        let list = BatteryHistoryStore.record(
                            vid: dev.vid,
                            pid: dev.pid,
                            percent: pct,
                            isCharging: isCharging,
                            pollingRateHz: dev.currentPollingRateHz ?? dev.interfaces.compactMap(\.pollingRateHz).max(),
                            fallbackID: dev.serialNumber ?? dev.displayName
                        )
                        updatedHistory[Self.profileKey(for: dev)] = list
                    }
                }
                self.batteryHistoryByKey = updatedHistory
                BatteryNotificationManager.shared.evaluate(devices: res.devices, settings: self.preferences.notifications)
                self.reapplySavedKeyboardModifiers(for: res.devices)

                let keyboardKeys = Set(res.devices.filter { $0.category == .keyboard }.map(Self.profileKey(for:)))
                if keyboardKeys.contains(where: { self.preferences.profilesByDeviceKey[$0] != nil }) {
                    var cleaned = self.preferences
                    for k in keyboardKeys { cleaned.profilesByDeviceKey.removeValue(forKey: k) }
                    self.preferences = cleaned
                    AppPreferencesStore.save(cleaned)
                }

                if includeExperimentalProbe {
                    self.lastProbes = res.devices.flatMap(\.experimentalProbes)
                    self.showToast("实验探测完成，共 \(self.lastProbes.count) 次请求", isError: false)
                }
                self.onStatusBarUpdate?(res)

                if let active = self.activeDevice {
                    let activeID = Self.deviceID(for: active)
                    self.selectedDeviceID = activeID
                    self.applySavedFeelProfileIfNeeded(for: active, showNotice: false)
                    if active.supportsSettingsEdit {
                        if alsoReloadSettings || self.settingsLoadedForDeviceID != activeID || self.currentSettings == nil {
                            self.reloadSettings(for: active)
                        }
                    } else {
                        self.currentSettings = nil
                        self.settingsLoadedForDeviceID = nil
                    }
                } else {
                    self.currentSettings = nil
                    self.settingsLoadedForDeviceID = nil
                }
            }
        }
    }

    func restartTimer() {
        timer?.invalidate()
        timer = nil
        guard !isSystemSleeping else { return }
        let interval = effectiveRefreshInterval
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(interval), repeats: true) { [weak self] _ in
            self?.refresh(includeExperimentalProbe: false)
        }
    }

    func reloadSettings(for deviceOverride: DeviceReport? = nil) {
        guard let device = deviceOverride ?? activeDevice, device.supportsSettingsEdit else { return }
        guard !isLoadingSettings else { return }
        let targetID = Self.deviceID(for: device)
        isLoadingSettings = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = SystemScanner.readSettings(vid: device.vid, pid: device.pid, locationID: device.locationID)
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingSettings = false
                switch res {
                case .success(let settings):
                    self.currentSettings = settings
                    self.settingsLoadedForDeviceID = targetID
                case .failure(let err):
                    if self.currentSettings == nil {
                        self.showToast(err.localizedDescription, isError: true)
                    }
                }
            }
        }
    }

    // MARK: - On-Board Hardware Writes

    func applyPollingRate(_ hz: Int) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        runSettingsWrite(successText: "已生效并回读确认 · 回报率 \(hz) Hz") {
            SystemScanner.setPollingRate(vid: device.vid, pid: device.pid, locationID: device.locationID, hz: hz)
        }
    }

    func applyActiveDpiStage(_ stage: Int) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        runSettingsWrite(successText: "已生效并回读确认 · 切换至第 \(stage) 档 DPI") {
            SystemScanner.setActiveDpiStage(vid: device.vid, pid: device.pid, locationID: device.locationID, stage: stage)
        }
    }

    func applyDpiStageValue(stage: Int, dpiX: Int, dpiY: Int) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        let label = dpiX == dpiY ? "\(dpiX)" : "\(dpiX)×\(dpiY)"
        runSettingsWrite(successText: "已生效并回读确认 · 档位 \(stage) 设为 \(label) DPI") {
            SystemScanner.setDpiStageValue(vid: device.vid, pid: device.pid, locationID: device.locationID, stage: stage, dpiX: dpiX, dpiY: dpiY)
        }
    }

    func applyDpiStageColor(stage: Int, r: UInt8, g: UInt8, b: UInt8, colorName: String) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        runSettingsWrite(successText: "已生效并回读确认 · 档位 \(stage) 指示灯改为\(colorName)") {
            SystemScanner.setDpiStageColor(vid: device.vid, pid: device.pid, locationID: device.locationID, stage: stage, r: r, g: g, b: b)
        }
    }

    func applyOnboardButton(buttonIndex: Int, actionType: UInt8, code1: UInt8, label: String) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        runSettingsWrite(successText: "已写入板载并回读确认 · 按键 \(buttonIndex) → \(label)") {
            SystemScanner.setOnboardButton(
                vid: device.vid,
                pid: device.pid,
                locationID: device.locationID,
                buttonIndex: buttonIndex,
                actionType: actionType,
                code1: code1
            )
        }
    }

    func resetOnboardButtons() {
        guard let device = activeDevice, !isApplyingSetting else { return }
        runSettingsWrite(successText: "已恢复 X1 全部板载按键默认值") {
            SystemScanner.resetOnboardButtons(vid: device.vid, pid: device.pid, locationID: device.locationID)
        }
    }

    func applySleep(autoSleep: Bool?, seconds: Int?) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        var parts: [String] = []
        if let autoSleep { parts.append("自动休眠\(autoSleep ? "已开启" : "已关闭")") }
        if let seconds {
            parts.append(seconds % 60 == 0 ? "休眠等待 \(seconds / 60) 分钟" : "休眠等待 \(seconds) 秒")
        }
        runSettingsWrite(successText: "已生效并回读确认 · \(parts.joined(separator: "，"))") {
            SystemScanner.setSleepSettings(vid: device.vid, pid: device.pid, locationID: device.locationID, autoSleep: autoSleep, seconds: seconds)
        }
    }

    func applySensor(liftOffMm: Int?, angleSnap: Bool?, motionSync: Bool?, rippleControl: Bool?) {
        guard let device = activeDevice, !isApplyingSetting else { return }
        var parts: [String] = []
        if let liftOffMm { parts.append("静默高度 \(liftOffMm) mm") }
        if let motionSync { parts.append("移动同步\(motionSync ? "开" : "关")") }
        if let angleSnap { parts.append("直线修正\(angleSnap ? "开" : "关")") }
        if let rippleControl { parts.append("波纹控制\(rippleControl ? "开" : "关")") }
        runSettingsWrite(successText: "已生效并回读确认 · \(parts.joined(separator: "，"))") {
            SystemScanner.setSensorSettings(
                vid: device.vid,
                pid: device.pid,
                locationID: device.locationID,
                liftOffMm: liftOffMm,
                angleSnap: angleSnap,
                motionSync: motionSync,
                rippleControl: rippleControl
            )
        }
    }

    private func runSettingsWrite(
        successText: String,
        work: @escaping () -> Result<MouseSettings, SettingsError>
    ) {
        let targetID = activeDevice.map(Self.deviceID(for:))
        isApplyingSetting = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = work()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isApplyingSetting = false
                switch res {
                case .success(let updated):
                    self.currentSettings = updated
                    self.settingsLoadedForDeviceID = targetID
                    self.showToast(successText, isError: false)
                    self.refresh()
                case .failure(let err):
                    self.showToast(err.localizedDescription, isError: true)
                }
            }
        }
    }

    // MARK: - Universal macOS System Pointer / Scroll Setters (Auto-saved per mouse)

    func applySystemTrackingSpeed(_ speed: Double) {
        systemSettings = SystemMousePrefs.setTrackingSpeed(speed)
        if let dev = activeDevice { saveCurrentFeelToDevice(dev) }
        showToast(String(format: "已生效 · 系统指针速度 %.2f", systemSettings.trackingSpeed), isError: false)
    }

    func applySystemDisableAcceleration(_ disabled: Bool) {
        let fallback = systemSettings.trackingSpeed > 0 ? systemSettings.trackingSpeed : SystemMouseSettings.macOSDefaults.trackingSpeed
        systemSettings = SystemMousePrefs.setDisableAcceleration(disabled, fallbackSpeed: fallback)
        if let dev = activeDevice { saveCurrentFeelToDevice(dev) }
        showToast(disabled ? "已生效 · 关闭系统指针加速（原始线性）" : "已生效 · 恢复 macOS 指针加速曲线", isError: false)
    }

    func applySystemScrollSpeed(_ speed: Double) {
        systemSettings = SystemMousePrefs.setScrollSpeed(speed)
        if let dev = activeDevice { saveCurrentFeelToDevice(dev) }
        showToast(String(format: "已生效 · 滚轮滚动速度 %.2f", systemSettings.scrollSpeed), isError: false)
    }

    func applySystemDoubleClick(_ seconds: Double) {
        systemSettings = SystemMousePrefs.setDoubleClickInterval(seconds)
        if let dev = activeDevice { saveCurrentFeelToDevice(dev) }
        showToast(String(format: "已生效 · 双击间隔 %.2f 秒", systemSettings.doubleClickInterval), isError: false)
    }

    func applySystemSwapButtons(_ swapped: Bool) {
        systemSettings = SystemMousePrefs.setSwapLeftRightButtons(swapped)
        if let dev = activeDevice { saveCurrentFeelToDevice(dev) }
        showToast(swapped ? "已生效 · 左手模式（左右主副键互换）" : "已生效 · 右手标准按键模式", isError: false)
    }

    func resetSystemMouseSettings() {
        systemSettings = SystemMousePrefs.resetToMacOSDefaults()
        if let dev = activeDevice, dev.category == .mouse { saveCurrentFeelToDevice(dev) }
        showToast("已恢复 macOS 系统默认指针与滚轮参数", isError: false)
    }

    // MARK: - Universal Keyboard Preferences & Per-Keyboard Modifier Remapping (hidutil)

    func keyboardModifierProfile(for dev: DeviceReport) -> KeyboardModifierProfile {
        let key = Self.profileKey(for: dev)
        return preferences.keyboardModifiersByDeviceKey[key] ?? .macOSDefault
    }

    func applyKeyboardModifiers(_ profile: KeyboardModifierProfile, for dev: DeviceReport) {
        let key = Self.profileKey(for: dev)
        var next = preferences
        if profile.isDefault {
            next.keyboardModifiersByDeviceKey.removeValue(forKey: key)
        } else {
            next.keyboardModifiersByDeviceKey[key] = profile
        }
        preferences = next
        AppPreferencesStore.save(next)

        let vid: Int? = (dev.vid == 0 && dev.pid == 0) ? nil : dev.vid
        let pid: Int? = (dev.vid == 0 && dev.pid == 0) ? nil : dev.pid
        let ok = SystemKeyboardPrefs.applyModifierProfile(profile, vid: vid, pid: pid)
        if ok {
            appliedKeyboardKeys.insert(key)
            if profile.isDefault {
                showToast("已恢复「\(dev.displayName)」默认键位布局", isError: false)
            } else {
                var parts: [String] = []
                if profile.swapOptionAndCommand { parts.append("Alt↔⌘ 互换") }
                if profile.capsLockAction != .defaultAction { parts.append("Caps→\(profile.capsLockAction.shortLabel)") }
                showToast("已生效 · \(parts.joined(separator: " / "))", isError: false)
            }
        } else {
            showToast("应用键盘键位映射失败（请确认键盘已连接）", isError: true)
        }
    }

    private func reapplySavedKeyboardModifiers(for devices: [DeviceReport]) {
        for dev in devices where dev.category == .keyboard {
            let key = Self.profileKey(for: dev)
            guard let saved = preferences.keyboardModifiersByDeviceKey[key], !saved.isDefault else { continue }
            guard !appliedKeyboardKeys.contains(key) else { continue }
            let vid: Int? = (dev.vid == 0 && dev.pid == 0) ? nil : dev.vid
            let pid: Int? = (dev.vid == 0 && dev.pid == 0) ? nil : dev.pid
            if SystemKeyboardPrefs.applyModifierProfile(saved, vid: vid, pid: pid) {
                appliedKeyboardKeys.insert(key)
            }
        }
        // Clear cache for disconnected keyboards so they re-apply on next reconnect
        let liveKeys = Set(devices.filter { $0.category == .keyboard }.map(Self.profileKey(for:)))
        appliedKeyboardKeys = appliedKeyboardKeys.intersection(liveKeys)
    }

    func applyKeyboardRepeat(_ value: Int) {
        systemKeyboardSettings = SystemKeyboardPrefs.setKeyRepeat(value)
        showToast("已生效 · 按键重复速度设为 \(systemKeyboardSettings.keyRepeat)", isError: false)
    }

    func applyKeyboardDelay(_ value: Int) {
        systemKeyboardSettings = SystemKeyboardPrefs.setInitialKeyRepeat(value)
        showToast("已生效 · 重复前延迟设为 \(systemKeyboardSettings.initialKeyRepeat)", isError: false)
    }

    func applyKeyboardHoldRepeat(_ enabled: Bool) {
        systemKeyboardSettings = SystemKeyboardPrefs.setPressAndHoldRepeat(enabled)
        showToast(enabled ? "已开启长按连续输入（新打开的应用生效）" : "已恢复 macOS 默认长按重音弹窗", isError: false)
    }

    func applyKeyboardFnStandard(_ enabled: Bool) {
        systemKeyboardSettings = SystemKeyboardPrefs.setFnStandardFunctionKeys(enabled)
        showToast(enabled ? "已生效 · F1–F12 作为标准功能键" : "已生效 · F1–F12 作为媒体与亮度键", isError: false)
    }

    func resetKeyboardSettings(for dev: DeviceReport) {
        systemKeyboardSettings = SystemKeyboardPrefs.resetSystemDefaults()
        applyKeyboardModifiers(.macOSDefault, for: dev)
        showToast("已恢复 macOS 默认键盘键位与打字设置", isError: false)
    }

    // MARK: - Diagnostics & Export

    func startBaselineCapture() {
        guard diffStage == .idle || diffStage == .done else { return }
        diffResult = nil
        diffStage = .capturingBaseline
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let pkts = SystemScanner.capturePackets(seconds: 3)
            DispatchQueue.main.async {
                guard let self else { return }
                self.baselinePackets = pkts
                self.diffStage = .waitingAction
            }
        }
    }

    func startAfterCapture() {
        guard diffStage == .waitingAction else { return }
        diffStage = .capturingAfter
        let base = baselinePackets
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let afterPkts = SystemScanner.capturePackets(seconds: 3)
            let diff = CaptureDiffAnalyzer.compare(baseline: base, after: afterPkts)
            DispatchQueue.main.async {
                guard let self else { return }
                self.diffResult = diff
                self.diffStage = .done
            }
        }
    }

    func resetDiff() {
        diffStage = .idle
        diffResult = nil
        baselinePackets = []
    }

    func requestExperimentalProbeWithConfirmation() {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "确认执行实验性只读查询？"
        alert.informativeText = "该操作仅向未公开协议的 64B 私有 Feature 接口发送已知只读查询帧，不修改 DPI、按键、宏或固件。"
        let cancelBtn = alert.addButton(withTitle: "取消")
        cancelBtn.keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: "仅发送只读查询")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertSecondButtonReturn {
            refresh(includeExperimentalProbe: true)
        }
    }

    func copyDiagnostics() {
        guard let scanResult else { return }
        var text = TextFormatter.render(scanResult, verbose: true)
        text += "\n\n" + TextFormatter.renderSystemSettings(systemSettings)
        if let active = activeDevice, let settings = currentSettings {
            text += "\n\n" + TextFormatter.renderSettings(settings, device: active)
        }
        if let diffResult {
            text += "\n\n=== 插拔对比差异 ===\n" + CaptureDiffAnalyzer.format(diffResult)
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("已复制诊断报告（不含隐私信息）", isError: false)
    }

    func exportJSON() {
        guard let scanResult else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(scanResult) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "mouse-center-report.json"
        panel.allowedContentTypes = [.json]
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url)
                showToast("已导出 JSON 报告", isError: false)
            } catch {
                showToast("导出失败：\(error.localizedDescription)", isError: true)
            }
        }
    }

    private func writeLaunchAgentPlist() {
        let url = Self.launchAgentURL
        let appExec = Bundle.main.executablePath ?? "/Applications/MacMouseCenter.app/Contents/MacOS/MacMouseCenter"
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>Label</key>
            <string>\(Self.launchAgentLabel)</string>
            <key>ProgramArguments</key>
            <array>
                <string>\(appExec)</string>
            </array>
            <key>RunAtLoad</key>
            <true/>
        </dict>
        </plist>
        """
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? plist.write(to: url, atomically: true, encoding: .utf8)
    }

    func toggleLaunchAtLogin() {
        let url = Self.launchAgentURL
        if launchAtLogin {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: Self.legacyLaunchAgentURL)
            launchAtLogin = false
            showToast(L10n.t("已关闭开机自启", "Launch at login disabled"), isError: false)
        } else {
            let appExec = Bundle.main.executablePath ?? "/Applications/MacMouseCenter.app/Contents/MacOS/MacMouseCenter"
            let plist = """
            <?xml version="1.0" encoding="UTF-8"?>
            <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
            <plist version="1.0">
            <dict>
                <key>Label</key>
                <string>\(Self.launchAgentLabel)</string>
                <key>ProgramArguments</key>
                <array>
                    <string>\(appExec)</string>
                </array>
                <key>RunAtLoad</key>
                <true/>
            </dict>
            </plist>
            """
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try plist.write(to: url, atomically: true, encoding: .utf8)
                try? FileManager.default.removeItem(at: Self.legacyLaunchAgentURL)
                launchAtLogin = true
                showToast(L10n.t("已开启开机自启", "Launch at login enabled"), isError: false)
            } catch {
                showToast(L10n.t("设置开机自启失败：\(error.localizedDescription)", "Failed to enable launch at login: \(error.localizedDescription)"), isError: true)
            }
        }
    }

    func openProtocolsConfigFolder() {
        let url = CustomProtocolStore.defaultConfigURL
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            let template = """
            [
              {
                "id": "example_custom_template",
                "name": "Declarative v2 Read-Only Protocol Example (set enabled=true after filling offsets)",
                "enabled": false,
                "vidHex": "0x2717",
                "pidHex": "0x50A5",
                "usagePageHex": "0xFFFF",
                "reportType": "feature",
                "reportID": 0,
                "reportLength": 64,
                "queryHex": "00 08 81 01 02 00",
                "checksumType": "sum16_le",
                "checksumRange": [0, 61],
                "checksumOffset": 62,
                "matchOffset": 0,
                "matchValueHex": "0x01",
                "percentOffset": 6,
                "percentEncoding": "u8",
                "chargeStateOffset": 4,
                "chargingValues": [2],
                "fullValues": [4],
                "dischargingValues": [1, 3]
              }
            ]
            """
            try? template.write(to: url, atomically: true, encoding: .utf8)
        }
        NSWorkspace.shared.activateFileViewerSelecting([url])
        showToast(L10n.t("已打开自定义协议配置目录 (~/.config/mac-mouse-center)", "Opened custom protocol folder (~/.config/mac-mouse-center)"), isError: false)
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastIsError = isError
        statusToast = message
        DispatchQueue.main.asyncAfter(deadline: .now() + (isError ? 3.8 : 2.6)) { [weak self] in
            if self?.statusToast == message {
                self?.statusToast = nil
            }
        }
    }

    private func setupHotplugMonitor() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifyPort = port
        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOServiceMatchingCallback = { refcon, iterator in
            var changed = false
            while true {
                let svc = IOIteratorNext(iterator)
                if svc == IO_OBJECT_NULL { break }
                IOObjectRelease(svc)
                changed = true
            }
            guard changed, let refcon else { return }
            let store = Unmanaged<MouseStore>.fromOpaque(refcon).takeUnretainedValue()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                store.refresh(alsoReloadSettings: true)
            }
        }

        if let m1 = IOServiceMatching(kIOHIDDeviceKey) {
            IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, m1, callback, ctx, &matchIter)
            while case let svc = IOIteratorNext(matchIter), svc != IO_OBJECT_NULL { IOObjectRelease(svc) }
        }
        if let m2 = IOServiceMatching(kIOHIDDeviceKey) {
            IOServiceAddMatchingNotification(port, kIOTerminatedNotification, m2, callback, ctx, &removeIter)
            while case let svc = IOIteratorNext(removeIter), svc != IO_OBJECT_NULL { IOObjectRelease(svc) }
        }
    }
}
