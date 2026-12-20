import AppKit
import Sparkle

/// 새 버전 받기. 방식은 사용자가 고릅니다.
@MainActor @Observable final class Updater: NSObject, SPUUpdaterDelegate, @preconcurrency SPUStandardUserDriverDelegate {
    private let preferences: Preferences
    /// 덮개 켜두기나 파일 작업처럼 끊으면 안 되는 일을 하고 있는지
    @ObservationIgnored var isBusy: () -> Bool = { false }
    @ObservationIgnored var notify: (_ symbol: String, _ title: String, _ detail: String) -> Void = { _, _, _ in }
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var waiting: Task<Void, Never>?

    init(preferences: Preferences) {
        self.preferences = preferences
        super.init()
    }

    func start() {
        guard controller == nil else { return }
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        controller = c
        adoptChoice()
        apply()
        c.startUpdater()
    }

    /// 업데이트 창에서 ‘자동 다운로드 및 설치’를 체크했으면 설정에도 옮깁니다.
    func adoptChoice() {
        if preferences.updateMode == .ask, controller?.updater.automaticallyDownloadsUpdates == true { preferences.updateMode = .silent }
    }

    func apply() {
        guard let u = controller?.updater else { return }
        u.automaticallyChecksForUpdates = preferences.updateMode != .manual
        u.automaticallyDownloadsUpdates = preferences.updateMode == .silent
    }

    func check() {
        NSApp.activate()
        controller?.checkForUpdates(nil)
    }

    var lastCheck: Date? { controller?.updater.lastUpdateCheckDate }

    /// 하던 일이 끝나고, `idle`초 동안 마우스와 키보드를 쓰지 않으면 이어 갑니다.
    private func whenFree(idle: Double, _ go: @escaping () -> Void) {
        waiting?.cancel()
        waiting = Task { [weak self] in
            while !Task.isCancelled {
                let quiet = [CGEventType.mouseMoved, .keyDown, .leftMouseDown, .scrollWheel].allSatisfy { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) >= idle }
                if let self, !self.isBusy(), quiet { return go() }
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    // ‘조용히’: 앱을 끌 때까지 기다리지 않고, 쉬는 동안 바꿔 줍니다.
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock: @escaping () -> Void) -> Bool {
        guard preferences.updateMode == .silent else { return false }
        UserDefaults.standard.set(item.displayVersionString, forKey: "installedQuietly")
        // 시험할 때만 `quietSeconds`로 줄입니다.
        let quiet = UserDefaults.standard.double(forKey: "quietSeconds")
        whenFree(idle: quiet > 0 ? quiet : 120, immediateInstallationBlock)
        return true
    }

    // ‘물어보고’: 허락한 뒤에도 하던 일이 있으면 끝날 때까지 기다립니다.
    func updater(_ updater: SPUUpdater, shouldPostponeRelaunchForUpdate item: SUAppcastItem, untilInvokingBlock installHandler: @escaping () -> Void) -> Bool {
        guard isBusy() else { return false }
        notify("arrow.down.circle", "하던 일이 끝나면 업데이트합니다", "덮개 켜두기나 PDF 작업을 기다립니다")
        whenFree(idle: 0, installHandler)
        return true
    }

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        if !state.userInitiated { notify("arrow.down.circle", "Ripple \(update.displayVersionString)이 나왔습니다", "바뀐 점을 보고 정할 수 있습니다") }
    }

    /// 조용히 바뀐 뒤 처음 켜졌으면 한 번 알려 줍니다.
    func tellIfUpdated() {
        let store = UserDefaults.standard, now = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        if let v = store.string(forKey: "installedQuietly"), v == now { notify("checkmark", "Ripple이 \(v)으로 바뀌었습니다", "") }
        store.removeObject(forKey: "installedQuietly")
    }
}
