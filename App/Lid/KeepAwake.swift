import AppKit
import RippleCore
import ServiceManagement

/// 관리자 도우미에게 잠자기 막기를 부탁하고, 덮개를 닫은 동안을 기록합니다.
@MainActor @Observable final class KeepAwake {
    enum Helper { case missing, needsApproval, ready }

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

    @ObservationIgnored var notify: (_ symbol: String, _ title: String, _ detail: String) -> Void = { _, _, _ in }
    @ObservationIgnored var askApproval: () -> Void = {}
    private let preferences: Preferences
    private var connection: NSXPCConnection?
    private var loop: Task<Void, Never>?
    private var activity: NSObjectProtocol?
    private var beats: [Heartbeat] = []
    private var lidWasClosed = false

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
            if !isOn { unlink() }
            return notify("exclamationmark.triangle", "켜지 못했습니다", problem)
        }
        let wasOn = isOn
        isOn = true
        await step()
        guard isOn, !wasOn else { return }
        notify("laptopcomputer", "덮개 켜두기 켜짐", preferences.duration == .unplugged ? "전원을 빼면 꺼집니다" : "\(preferences.duration.title) 뒤나 배터리 \(preferences.batteryFloor)%에서 꺼집니다")
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "덮개를 닫아도 켜 두는 중")
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                await self?.step()
            }
        }
    }

    /// 배터리나 시간과 상관없이 언제나 끌 수 있습니다.
    func turnOff() async {
        guard isAwake else { return }
        await ask(fallback: ()) { helper, done in helper.end { done(()) } }
        stopped(.asked)
    }

    /// 켜져 있는 동안 설정을 바꾸면 바로 반영합니다.
    func applyPreferences() { if isOn { Task { await turnOn() } } }

    private func step() async {
        guard isOn else { return }
        let r: (Bool, Int, String?) = await ask(fallback: (false, 0, "silent")) { helper, done in helper.renew { done(($0, $1, $2)) } }
        guard isOn else { return }
        guard r.0 else { return stopped(r.2.flatMap(AwakeLease.Ending.init) ?? .silent) }
        remaining = r.1 < 0 ? nil : r.1
        refresh()
        watchLid()
    }

    private func stopped(_ why: AwakeLease.Ending) {
        guard isAwake else { return }
        watchLid()
        isOn = false
        remaining = nil
        loop?.cancel()
        loop = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        unlink()
        if !lidWasClosed { beats = [] }
        refresh()
        if Power.sleepDisabled {
            notify("exclamationmark.triangle", "잠자기 설정을 되돌리지 못했습니다", "덮개 켜두기를 한 번 더 꺼 주세요")
        } else {
            notify("laptopcomputer", "덮개 켜두기 꺼짐", why == .asked ? "이제 덮개를 닫으면 잠듭니다" : why.reason)
        }
    }

    // MARK: 덮개

    private func watchLid() {
        let beat = Power.beat()
        if beat.lidClosed {
            beats.append(beat)
            if !lidWasClosed, preferences.darkWhenClosed, !hasOtherScreen { darken() }
        } else if lidWasClosed {
            beats.append(beat)
            report()
        }
        lidWasClosed = beat.lidClosed
    }

    /// 덮개를 열면 그동안 정말 켜져 있었는지 알려 줍니다.
    private func report() {
        let r = LidReport.make(from: beats, needed: 0)
        beats = []
        guard r.total >= 5 else { return }
        let time = r.total < 90 ? "\(Int(r.total))초" : "\(Int((r.total / 60).rounded()))분"
        if r.asleep > 0 { notify("moon.zzz", "덮개를 닫은 동안 잠들었습니다", "\(time) 가운데 \(Int(r.asleep))초") }
        else { notify("checkmark", "덮개를 닫은 \(time) 동안 켜져 있었습니다", r.batteryUsed.map { $0 > 0 ? "배터리 \($0)% 사용" : "" } ?? "") }
    }

    /// 외부 모니터를 쓰고 있으면 화면을 끄지 않습니다.
    private var hasOtherScreen: Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// 화면을 끕니다. 잠그는 것은 맥의 ‘잠금 화면’ 설정을 따릅니다.
    private func darken() {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/pmset")
        p.arguments = ["displaysleepnow"]
        try? p.run()
    }
}
