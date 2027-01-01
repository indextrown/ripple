import AppKit
import RippleCore
import ServiceManagement

/// 관리자 도우미에게 잠자기 막기를 부탁하고, 덮개를 닫은 동안을 지켜봅니다.
@MainActor @Observable final class KeepAwake {
    enum Helper { case missing, needsApproval, ready }
    struct Record: Equatable { let at: Date, title: String, detail: String }

    private(set) var isOn = false
    /// Ripple이 켜지 않았는데 맥의 잠자기가 막혀 있음. 지난번에 되돌리지 못했거나 다른 앱이 켠 것입니다.
    private(set) var leftOn = false
    /// 덮개를 닫아도 맥이 깨어 있는지. 스위치와 아이콘은 이 값을 보여 줍니다.
    var isAwake: Bool { isOn || leftOn }
    private(set) var isStarting = false
    /// 남은 초. 시간 제한이 없으면 nil입니다.
    private(set) var remaining: Int?
    private(set) var battery: Int?
    private(set) var hot = false
    private(set) var helper = Helper.missing
    /// 저절로 꺼졌거나 덮개를 열었을 때의 마지막 기록. 알림을 놓쳐도 메뉴 막대에서 볼 수 있습니다.
    private(set) var last: Record?

    /// 누른 사람이 바로 볼 답
    @ObservationIgnored var notify: (_ symbol: String, _ title: String, _ detail: String) -> Void = { _, _, _ in }
    /// 저절로 일어난 일. 화면을 볼 수 있을 때까지 미룹니다.
    @ObservationIgnored var tell: (_ symbol: String, _ title: String, _ detail: String) -> Void = { _, _, _ in }
    @ObservationIgnored var askApproval: () -> Void = {}
    private let preferences: Preferences
    private var connection: NSXPCConnection?
    private var loop: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var applying: Task<Void, Never>?
    private var lid = LidWatch()

    @ObservationIgnored private var linkOptions = NSXPCConnection.Options.privileged

    private var service: SMAppService { .daemon(plistName: HelperLink.plist) }

    init(preferences: Preferences) {
        self.preferences = preferences
        refresh()
    }

    func refresh() {
        helper = switch service.status { case .enabled: .ready; case .requiresApproval: .needsApproval; default: .missing }
        let b = Power.battery()
        battery = b.level
        hot = ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue
        leftOn = helper == .ready && !isOn && !isStarting && Power.sleepDisabled
    }

    // MARK: 도우미

    /// 도우미를 등록하고, 허락이 필요하면 시스템 설정을 엽니다.
    func installHelper() {
        if service.status != .enabled { try? service.register() }
        refresh()
        if helper != .ready { SMAppService.openSystemSettingsLoginItems() }
    }

    func removeHelper() async {
        await turnOff()
        unlink()
        try? await service.unregister()
        refresh()
    }

    /// 앱이 새 버전으로 바뀌었으면, 예전 도우미를 끝내 새것이 켜지게 합니다.
    func replaceOldHelper() async {
        guard helper == .ready else { return }
        let mine = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
        let theirs: String? = await ask(fallback: nil) { helper, done in helper.version { done($0) } }
        if let theirs, theirs != mine { await ask(fallback: ()) { helper, done in helper.retire { done(()) } } }
        unlink()
    }

    /// 쓰지 않을 때는 연결을 끊습니다. 그러면 도우미도 잠시 뒤 물러납니다.
    private func unlink() {
        connection?.invalidate()
        connection = nil
    }

    private func link() -> NSXPCConnection {
        if let connection { return connection }
        let c = NSXPCConnection(machServiceName: HelperLink.helperID, options: linkOptions)
        c.remoteObjectInterface = NSXPCInterface(with: RippleHelperProtocol.self)
        if let requirement = HelperLink.requirement(for: HelperLink.helperID) { c.setCodeSigningRequirement(requirement) }
        let id = ObjectIdentifier(c)
        c.invalidationHandler = { @Sendable [weak self] in Task { @MainActor in if let self, self.connection.map(ObjectIdentifier.init) == id { self.connection = nil } } }
        c.resume()
        connection = c
        return c
    }

    /// 도우미가 답하지 않아도 멈추지 않게, 오류와 4초 제한을 함께 둡니다.
    private func ask<T: Sendable>(fallback: T, _ call: @escaping (RippleHelperProtocol, @escaping @Sendable (T) -> Void) -> Void) async -> T {
        let c = link()
        return await withCheckedContinuation { continuation in
            let once = Once(continuation)
            let proxy = c.remoteObjectProxyWithErrorHandler { @Sendable _ in once.finish(fallback) }
            guard let helper = proxy as? RippleHelperProtocol else { return once.finish(fallback) }
            DispatchQueue.global().asyncAfter(deadline: .now() + 4) { @Sendable in once.finish(fallback) }
            call(helper) { once.finish($0) }
        }
    }

    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Never>?
        init(_ c: CheckedContinuation<T, Never>) { continuation = c }
        func finish(_ value: T) {
            let c = lock.withLock { defer { continuation = nil }; return continuation }
            c?.resume(returning: value)
        }
    }

    #if DEBUG
    /// 자동 시험용. `userAgent`면 시스템 대신 로그인 세션에 띄운 도우미를 찾습니다.
    func tryLink(userAgent: Bool) async -> (version: String?, begin: String?) {
        connection?.invalidate()
        connection = nil
        linkOptions = userAgent ? [] : .privileged
        defer { connection?.invalidate(); connection = nil; linkOptions = .privileged }
        let version: String? = await ask(fallback: nil) { helper, done in helper.version { done($0) } }
        let begin: String? = await ask(fallback: nil) { helper, done in helper.begin(seconds: 60, batteryFloor: 20) { done($0 ?? "켜짐") } }
        return (version, begin)
    }
    #endif

    // MARK: 켜고 끄기

    func toggle() { Task { if isAwake { await turnOff() } else { await turnOn() } } }

    func turnOn() async {
        refresh()
        guard helper == .ready else { return askApproval() }
        guard !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        let problem: String? = await ask(fallback: "도우미가 응답하지 않습니다") { [preferences] helper, done in
            helper.begin(seconds: preferences.duration.rawValue, batteryFloor: preferences.batteryFloor) { done($0) }
        }
        if let problem {
            // 켜 둔 채 바꾼 조건에 이미 닿았으면 도우미가 바로 껐습니다. 까닭은 step이 알립니다.
            if isOn { return await step() }
            unlink()
            return notify("exclamationmark.triangle", "켜지 못했습니다", problem)
        }
        let wasOn = isOn
        if !wasOn { (lid, last) = (LidWatch(), nil) }
        isOn = true
        await step()
        guard isOn, !wasOn else { return }
        notify("laptopcomputer", "덮개 켜두기 켜짐", preferences.duration == .unplugged ? "전원을 빼면 꺼집니다" : "\(preferences.duration.title) 뒤나 배터리 \(preferences.batteryFloor)%에서 꺼집니다")
        watch()
    }

    /// 배터리나 시간과 상관없이 언제나 끌 수 있습니다.
    func turnOff() async {
        guard isAwake else { return }
        await ask(fallback: ()) { helper, done in helper.end { done(()) } }
        stopped(.asked)
    }

    /// 켜져 있는 동안 바꾼 설정을 반영합니다. 막대를 끄는 동안에는 손을 뗄 때까지 기다립니다.
    func applyPreferences() {
        applying?.cancel()
        applying = Task {
            repeat { try? await Task.sleep(for: .milliseconds(300)) } while !Task.isCancelled && (isStarting || NSEvent.pressedMouseButtons & 1 == 1)
            if !Task.isCancelled, isOn { await turnOn() }
        }
    }

    /// 켜 둔 동안, 그리고 덮개를 닫은 채 끝났으면 맥이 잠들 때까지 지켜봅니다.
    private func watch() {
        guard loop == nil else { return }
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "덮개를 닫아도 켜 두는 중")
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await self?.step()
            }
        }
    }

    private func unwatch() {
        loop?.cancel()
        loop = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    private func step() async {
        if isOn {
            let r: (Bool, Int, String?) = await ask(fallback: (false, 0, "silent")) { helper, done in helper.renew { done(($0, $1, $2)) } }
            guard isOn else { return }
            guard r.0 else { return stopped(r.2.flatMap(AwakeLease.Ending.init) ?? .silent) }
            remaining = r.1 < 0 ? nil : r.1
            refresh()
        }
        switch lid.look(scene, darken: preferences.darkWhenClosed) {
        case .darken: Task.detached { Power.pmset("displaysleepnow") }
        case .sleep: Task.detached { Power.pmset("sleepnow") }
        case let .opened(r): record(r.asleep > 0 ? "moon.zzz" : "checkmark", r.title, r.detail)
        case nil: break
        }
        if !isOn, lid.isDone { unwatch() }
    }

    private func stopped(_ why: AwakeLease.Ending) {
        guard isAwake else { return }
        if !isOn { lid = LidWatch() }
        let now = scene, closed = lid.end(now)
        isOn = false
        remaining = nil
        unlink()
        refresh()
        // macOS는 잠자기 막기가 풀려도 이미 닫힌 덮개를 다시 보지 않으므로, 쓰는 사람이 없을 때 직접 재웁니다.
        if lid.isDone { unwatch() } else { watch() }
        if Power.sleepDisabled {
            let problem = ("exclamationmark.triangle", "잠자기 설정을 되돌리지 못했습니다", "덮개 켜두기를 한 번 더 꺼 주세요")
            if why == .asked { notify(problem.0, problem.1, problem.2) } else { record(problem.0, problem.1, problem.2) }
        } else if why == .asked {
            notify("laptopcomputer", "덮개 켜두기 꺼짐", now.beat.lidClosed ? "다 쓰고 나면 맥이 잠듭니다" : "이제 덮개를 닫으면 잠듭니다")
        } else {
            record("laptopcomputer", "덮개 켜두기 꺼짐", closed.map { "\(why.reason). \($0.title)" } ?? why.reason)
        }
    }

    /// 저절로 일어난 일은 알림을 놓쳐도 볼 수 있게 남겨 둡니다.
    private func record(_ symbol: String, _ title: String, _ detail: String) {
        last = Record(at: .now, title: title, detail: detail)
        tell(symbol, title, detail)
    }

    private var scene: LidWatch.Scene {
        let beat = Power.beat()
        guard beat.lidClosed else { return .init(beat: beat) }
        return .init(beat: beat, screenOn: Power.screenOn, otherScreen: Power.otherScreen, held: Power.screenHeld, idle: Power.idle)
    }
}
