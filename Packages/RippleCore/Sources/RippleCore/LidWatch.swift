import Foundation

/// 덮개를 닫은 동안 화면을 언제 끄고, 켜두기가 끝난 뒤 언제 재울지 정합니다.
/// 판단만 하고 시스템은 건드리지 않아, 덮개를 닫지 않고도 시험할 수 있습니다.
public struct LidWatch: Sendable {
    /// 지금 맥의 모습
    public struct Scene: Sendable, Equatable {
        public var beat: Heartbeat
        /// 켜진 화면이 하나라도 있는지
        public var screenOn: Bool
        /// 내장 화면 말고 다른 화면이 있는지. 외부 모니터이거나, 원격 제어 앱이 만든 가상 화면입니다.
        public var otherScreen: Bool
        /// 화면을 켜 두라고 한 앱이 있는지. 영상을 틀었거나 원격으로 보는 중입니다.
        public var held: Bool
        /// 마우스나 키보드를 마지막으로 쓴 뒤 지난 시간(초). 원격으로 움직인 것도 셉니다.
        public var idle: Double

        public init(beat: Heartbeat, screenOn: Bool = true, otherScreen: Bool = false, held: Bool = false, idle: Double = 0) {
            self.beat = beat
            self.screenOn = screenOn
            self.otherScreen = otherScreen
            self.held = held
            self.idle = idle
        }
    }

    public enum Event: Sendable, Equatable {
        /// 화면을 끕니다. 잠그는 것은 맥의 ‘잠금 화면’ 설정을 따릅니다.
        case darken
        /// 맥을 재웁니다.
        case sleep
        /// 덮개를 열었습니다. 그동안 정말 켜져 있었는지 알려 줍니다.
        case opened(LidReport)
    }

    /// 이만큼 아무도 쓰지 않으면 자리를 비운 것으로 봅니다. 원격이 잠깐 끊겼다 이어질 틈이기도 합니다.
    public static let patience = 120.0
    /// 화면을 켜 두라는 앱이 있으면, 만지지 않고 보기만 하는 중일 수 있어 더 기다립니다.
    public static let heldPatience = 600.0

    private var beats: [Heartbeat] = []
    private var wasClosed: Bool?
    /// 덮개를 닫았는데 화면이 켜져 있거나 잠기지 않은 채로 있기 시작한 때
    private var exposedSince: Double?
    /// 우리가 끈 화면이 아직 꺼져 있는지
    private var dark = false
    /// 켜두기가 끝났을 때까지 잠든 시간. 이보다 늘면 그 뒤에 맥이 잠든 것입니다.
    private var asleepAtEnd: Double?
    private var nextTry = 0.0
    /// 켜두기가 끝난 뒤 더 볼 것이 없는지. 덮개를 열었거나 맥이 잠들었습니다.
    public private(set) var isDone = false

    public init() {}

    /// 몇 초마다 부릅니다. `darken`은 ‘덮개를 닫으면 화면 끄기’ 설정입니다.
    public mutating func look(_ s: Scene, darken: Bool) -> Event? {
        let now = s.beat.continuous, justClosed = s.beat.lidClosed && wasClosed == false
        wasClosed = s.beat.lidClosed
        guard s.beat.lidClosed else {
            (exposedSince, dark, isDone) = (nil, false, asleepAtEnd != nil)
            return report(until: s.beat).map(Event.opened)
        }
        // 꺼 둔 화면을 누가 다시 켰으면 그때부터 새로 셉니다. 원격 앱이 막 켠 화면을 바로 끄지 않습니다.
        if dark, s.screenOn || s.otherScreen { (dark, exposedSince) = (false, nil) }
        let exposed = s.screenOn || !s.beat.locked
        if s.otherScreen || !exposed { exposedSince = nil } else if exposedSince == nil { exposedSince = now }
        let unused = exposedSince.map { now - $0 >= Self.patience && s.idle >= (s.held ? Self.heldPatience : Self.patience) } ?? true

        if let asleepAtEnd {
            if s.beat.asleep - asleepAtEnd > 0.5 { isDone = true; return nil }
            guard !s.otherScreen, unused, now >= nextTry else { return nil }
            // 잠들지 못했으면 조금 뒤에 다시 해 봅니다.
            nextTry = now + Self.patience
            return .sleep
        }
        // 잠든 시간은 두 시계의 차이로 재므로 1분에 한 줄이면 충분합니다. 며칠을 닫아 둬도 쌓이지 않습니다.
        if beats.last.map({ now - $0.continuous >= 60 }) ?? true { beats.append(s.beat) }
        guard darken, !s.otherScreen, justClosed || (exposed && unused && !dark) else { return nil }
        (dark, exposedSince) = (true, now)
        return .darken
    }

    /// 켜두기가 끝났습니다. 덮개를 닫은 채였으면 그때까지의 기록을 돌려주고, 이제부터는 언제 재울지만 봅니다.
    public mutating func end(_ s: Scene) -> LidReport? {
        asleepAtEnd = s.beat.asleep
        isDone = !s.beat.lidClosed
        return report(until: s.beat)
    }

    /// 잠깐 닫았다 연 것은 알리지 않습니다.
    private mutating func report(until last: Heartbeat) -> LidReport? {
        defer { beats = [] }
        guard !beats.isEmpty else { return nil }
        let r = LidReport.make(from: beats + [last], needed: 0)
        return r.total >= 5 ? r : nil
    }
}
