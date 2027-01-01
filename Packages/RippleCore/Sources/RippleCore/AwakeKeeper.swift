import Foundation

/// 관리자 도우미의 알맹이. 켤 때 표시를 남기고, 끝나면 맥이 다시 잠들 수 있게 되돌립니다.
/// 설정을 바꾸는 일과 시계를 밖에서 받아, 실제 맥을 건드리지 않고 시험할 수 있습니다.
public final class AwakeKeeper: @unchecked Sendable {
    public struct World: Sendable {
        public var setSleepDisabled: @Sendable (Bool) -> Bool
        public var isSleepDisabled: @Sendable () -> Bool
        public var now: @Sendable () -> Double
        public var power: @Sendable () -> (battery: Int?, onPower: Bool, thermal: Int)
        /// 쓴 값이 반영되기를 기다리는 한 걸음
        public var wait: @Sendable () -> Void
        /// 덮개를 닫은 채면 맥을 재웁니다. macOS는 잠자기 막기가 풀려도 이미 닫힌 덮개를 다시 보지 않습니다.
        public var sleepIfClosed: @Sendable () -> Void

        public init(setSleepDisabled: @escaping @Sendable (Bool) -> Bool, isSleepDisabled: @escaping @Sendable () -> Bool,
                    now: @escaping @Sendable () -> Double, power: @escaping @Sendable () -> (battery: Int?, onPower: Bool, thermal: Int),
                    wait: @escaping @Sendable () -> Void = { usleep(50_000) }, sleepIfClosed: @escaping @Sendable () -> Void = {}) {
            self.setSleepDisabled = setSleepDisabled
            self.isSleepDisabled = isSleepDisabled
            self.now = now
            self.power = power
            self.wait = wait
            self.sleepIfClosed = sleepIfClosed
        }
    }

    private let world: World
    /// 맥이 갑자기 꺼져도 다음에 켤 때 되돌릴 수 있게 남기는 표시. 되돌린 것을 확인해야 지웁니다.
    private let marker: URL
    private let lock = NSLock()
    private var lease: AwakeLease?
    private var lastEnding: AwakeLease.Ending?

    public init(world: World, marker: URL) {
        self.world = world
        self.marker = marker
    }

    public var isActive: Bool { lock.withLock { lease != nil } }

    /// 지난번에 되돌리지 못하고 끝났으면 지금 되돌립니다.
    public func recover() {
        lock.withLock {
            guard lease == nil, FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) else { return }
            restore()
        }
    }

    /// 켜거나, 켜 둔 채 조건을 바꿉니다. 켜지 못했으면 까닭을 돌려줍니다.
    public func begin(_ terms: AwakeLease.Terms) -> String? {
        lock.withLock {
            let now = world.now(), p = world.power()
            var fresh = lease ?? AwakeLease(terms, now: now)
            fresh.change(to: terms, now: now)
            if let no = fresh.ending(now: now, battery: p.battery, onPower: p.onPower, thermal: p.thermal) {
                // 켜 둔 채 바꾼 조건에 이미 닿았으면 바로 끕니다. 예전 조건으로 계속 켜 두지 않습니다.
                finish(no)
                return no == .unplugged ? "전원을 연결해야 시간 제한 없이 켤 수 있습니다" : no.reason
            }
            if lease == nil {
                do {
                    try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data().write(to: marker, options: .atomic)
                } catch { return "되돌릴 값을 적어 두지 못해 켜지 않았습니다" }
                guard set(true) else {
                    restore()
                    return "macOS가 잠자기 설정을 바꾸지 못하게 했습니다"
                }
            }
            lease = fresh
            lastEnding = nil
            return nil
        }
    }

    /// 앱이 살아 있다고 알립니다. 남은 시간(없으면 -1)과, 꺼졌다면 그 까닭을 돌려줍니다.
    public func renew() -> (active: Bool, remaining: Int, ending: String?) {
        lock.withLock {
            lease?.renew(now: world.now())
            guard let lease else { return (false, 0, lastEnding?.rawValue) }
            return (true, lease.remaining(now: world.now()) ?? -1, nil)
        }
    }

    public func end(_ why: AwakeLease.Ending) { lock.withLock { finish(why) } }

    /// 사용자가 직접 끕니다. 켠 기록이 없어도, 켜진 채 남은 설정까지 끕니다.
    public func clear() {
        lock.withLock {
            lease = nil
            lastEnding = .asked
            restore()
        }
    }

    /// 몇 초마다 불러 끝낼 때인지 봅니다.
    public func tick() {
        lock.withLock {
            let p = world.power()
            if let why = lease?.ending(now: world.now(), battery: p.battery, onPower: p.onPower, thermal: p.thermal) { finish(why) }
        }
    }

    private func finish(_ why: AwakeLease.Ending) {
        guard lease != nil else { return }
        lease = nil
        lastEnding = why
        restore()
        // 다른 까닭으로 끝나면 앱이 남아서, 쓰는 사람이 없을 때 재웁니다. 앱이 사라졌으면 여기서 재웁니다.
        if why == .silent { world.sleepIfClosed() }
    }

    private func restore() {
        // 지금 꺼짐으로 읽혀도 반드시 씁니다. 부팅 직후에는 저장된 ‘켜짐’이 아직 반영되지 않았을 수 있습니다.
        // 되돌리기에 실패하면 표시를 남겨, 다음 확인 때 다시 시도합니다.
        guard set(false) else { return }
        try? FileManager.default.removeItem(at: marker)
        rmdir(marker.deletingLastPathComponent().path(percentEncoded: false))
    }

    /// 값을 쓰고, 정말 바뀌었는지 1.5초까지 기다려 확인합니다. macOS는 쓴 값을 조금 늦게 반영하기도 합니다.
    private func set(_ disabled: Bool) -> Bool {
        guard world.setSleepDisabled(disabled) else { return false }
        for _ in 0..<30 where world.isSleepDisabled() != disabled { world.wait() }
        return world.isSleepDisabled() == disabled
    }
}
