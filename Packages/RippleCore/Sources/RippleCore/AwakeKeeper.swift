import Foundation

/// 관리자 도우미의 알맹이. 켤 때 원래 값을 적어 두고, 끝나면 그 값으로 되돌립니다.
/// 설정을 바꾸는 일과 시계를 밖에서 받아, 실제 맥을 건드리지 않고 시험할 수 있습니다.
public final class AwakeKeeper: @unchecked Sendable {
    public struct World: Sendable {
        public var setSleepDisabled: @Sendable (Bool) -> Bool
        public var isSleepDisabled: @Sendable () -> Bool
        public var now: @Sendable () -> Double
        public var power: @Sendable () -> (battery: Int?, onPower: Bool, thermal: Int)

        public init(setSleepDisabled: @escaping @Sendable (Bool) -> Bool, isSleepDisabled: @escaping @Sendable () -> Bool,
                    now: @escaping @Sendable () -> Double, power: @escaping @Sendable () -> (battery: Int?, onPower: Bool, thermal: Int)) {
            self.setSleepDisabled = setSleepDisabled
            self.isSleepDisabled = isSleepDisabled
            self.now = now
            self.power = power
        }
    }

    private let world: World
    /// 맥이 갑자기 꺼져도 다음에 켤 때 되돌릴 수 있게 남기는 표시. 원래 값이 들어 있습니다.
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
            guard lease == nil, let data = try? Data(contentsOf: marker) else { return }
            restore(to: data == Data("1".utf8))
        }
    }

    /// 켜지 못했으면 까닭을 돌려줍니다.
    public func begin(_ terms: AwakeLease.Terms) -> String? {
        lock.withLock {
            let fresh = AwakeLease(terms, now: world.now()), p = world.power()
            if let no = fresh.ending(now: world.now(), battery: p.battery, onPower: p.onPower, thermal: p.thermal) {
                return no == .unplugged ? "전원을 연결해야 시간 제한 없이 켤 수 있습니다" : no.reason
            }
            if lease == nil {
                do {
                    try FileManager.default.createDirectory(at: marker.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try Data((world.isSleepDisabled() ? "1" : "0").utf8).write(to: marker, options: .atomic)
                } catch { return "되돌릴 값을 적어 두지 못해 켜지 않았습니다" }
                guard world.setSleepDisabled(true), world.isSleepDisabled() else {
                    restore(to: false)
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
        restore(to: (try? Data(contentsOf: marker)) == Data("1".utf8))
    }

    private func restore(to disabled: Bool) {
        // 되돌리기에 실패하면 표시를 남겨, 다음 확인 때 다시 시도합니다.
        guard world.isSleepDisabled() == disabled || world.setSleepDisabled(disabled) else { return }
        try? FileManager.default.removeItem(at: marker)
        rmdir(marker.deletingLastPathComponent().path(percentEncoded: false))
    }
}
