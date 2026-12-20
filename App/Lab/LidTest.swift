import AppKit
import KkukCore

/// 덮개를 닫아도 맥이 깨어 있는지 재고, 끝나면 되돌립니다.
@MainActor @Observable final class LidTest {
    enum Phase: Equatable { case idle, asking, waiting, closed, keeping, finished(LidReport), stopped(String) }

    private(set) var phase: Phase = .idle
    private(set) var beats: [Heartbeat] = []
    private(set) var needed = 60.0
    private(set) var sleepDisabled = Power.sleepDisabled

    private var dog: Process?
    private var loop: Task<Void, Never>?
    private var activity: NSObjectProtocol?

    static let folder = URL.applicationSupportDirectory.appending(path: "KkukLab")
    private var setup = Watchdog(owner: getpid(), directory: LidTest.folder, seconds: 0, batteryFloor: 20)

    /// 링에서 켠 경우. 덮개를 열어도 끝내지 않고 정한 시간까지 이어 갑니다.
    private var keep = false
    @ObservationIgnored var onKeepBegan: () -> Void = {}
    @ObservationIgnored var onKeepEnded: (Bool) -> Void = { _ in }

    var isRunning: Bool { dog != nil }
    var isKeeping: Bool { phase == .keeping }

    func toggleKeep() {
        if isRunning { stop() } else { start(seconds: 3600, keep: true) }
    }
    var closedSoFar: Double { LidReport.make(from: beats, needed: needed).lidClosed }

    func refresh() { sleepDisabled = Power.sleepDisabled }

    /// 관리자 암호 창은 macOS가 띄웁니다. 앱은 암호를 보지 못합니다.
    private func admin(_ script: String, _ arguments: [String], done: @escaping @MainActor (Int32) -> Void) throws -> Process {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/osascript")
        p.arguments = ["-e", Watchdog.launcher(options: "with prompt \"덮개를 닫아도 맥이 잠들지 않게 하려고 합니다. 시험이 끝나면 되돌립니다.\" with administrator privileges"), script] + arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { p in
            let status = p.terminationStatus
            Task { @MainActor in done(status) }
        }
        try p.run()
        return p
    }

    func start(seconds: Double, keep: Bool = false) {
        guard !isRunning else { return }
        self.keep = keep
        needed = seconds
        beats = []
        setup.seconds = Int(seconds) + (keep ? 0 : 300)
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: setup.stopFile)
            try Data().write(to: setup.beatFile)
            phase = .asking
            dog = try admin(Watchdog.script(), setup.arguments) { [weak self] in self?.dogEnded($0) }
        } catch {
            dog = nil
            phase = .stopped("시험을 시작하지 못했습니다. \(error.localizedDescription)")
            return
        }
        // 앱이 느려지는 것만 막습니다. 잠자기를 막는 것은 감시 스크립트뿐이어야 시험이 정확합니다.
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "덮개 시험 기록")
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// 감시에게 되돌리라고 알립니다. 실제 정리는 감시가 끝난 뒤에 합니다.
    func stop() { try? Data().write(to: setup.stopFile) }

    /// 지난 시험이 되돌리지 못했을 때만 씁니다.
    func restoreNow() {
        _ = try? admin("/usr/bin/pmset -a disablesleep 0", []) { [weak self] _ in self?.refresh() }
    }

    private func tick() {
        let beat = Power.beat()
        sleepDisabled = beat.sleepDisabled
        try? Data().write(to: setup.beatFile)
        if phase == .asking {
            guard beat.sleepDisabled else { return }
            phase = keep ? .keeping : .waiting
            if keep { onKeepBegan() }
        }
        guard phase == .waiting || phase == .closed || phase == .keeping else { return }
        let before = closedSoFar
        beats.append(beat)
        if phase == .keeping { return }
        if beat.lidClosed { phase = .closed }
        if before < needed, closedSoFar >= needed { NSSound(named: "Glass")?.play() }
        // 닫자마자 잠들면 '닫힘' 기록 없이 시간만 비므로 그것도 끝난 것으로 봅니다.
        let slept = LidReport.make(from: beats, needed: needed).asleep > 0
        if !beat.lidClosed, phase == .closed || slept { finish() }
    }

    private func finish() {
        let report = LidReport.make(from: beats, needed: needed)
        phase = .finished(report)
        save(report)
        stop()
    }

    private func dogEnded(_ status: Int32) {
        loop?.cancel()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        dog = nil
        refresh()
        switch phase {
        case .asking: phase = .stopped("관리자 허락을 받지 않아 시작하지 않았습니다.")
        case .waiting: phase = .stopped("덮개를 닫기 전에 끝났습니다.")
        case .keeping:
            save(LidReport.make(from: beats, needed: needed))
            phase = .idle
            onKeepEnded(!sleepDisabled)
        case .closed:
            // 시간, 배터리 조건으로 감시가 먼저 끝난 경우입니다.
            let report = LidReport.make(from: beats, needed: needed)
            phase = .finished(report)
            save(report)
        default: break
        }
    }

    private struct Record: Codable { let report: LidReport; let beats: [Heartbeat] }
    static let resultFile = folder.appending(path: "lid-result.json")
    private func save(_ report: LidReport) {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        try? e.encode(Record(report: report, beats: beats)).write(to: Self.resultFile)
    }
}
