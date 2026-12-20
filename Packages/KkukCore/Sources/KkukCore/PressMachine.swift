import CoreGraphics

/// 누름을 아래 앱에 언제 전달할지.
public enum Delivery: String, Sendable, CaseIterable, Codable {
    /// 누르자마자 전달하고, 링이 열렸으면 '뗌'을 화면 밖 좌표로 바꿔 보냅니다.
    case passThrough
    /// 링이 열릴지 정해질 때까지 붙잡았다가, 아니면 그때 누름을 전달합니다.
    case holdBack
}

public enum Trigger: Sendable, Equatable { case left, middle }

public struct PressConfig: Sendable, Equatable {
    public var delivery: Delivery
    public var slots: Int
    /// 기다리는 동안 이보다 많이 움직이면 드래그로 보고 링을 열지 않습니다.
    public var slop: CGFloat

    public init(delivery: Delivery = .passThrough, slots: Int = 8, slop: CGFloat = 4) {
        self.delivery = delivery
        self.slots = slots
        self.slop = slop
    }
}

/// 마우스 입력만 받아 링을 열고 고르고 닫는 순서를 정합니다. 시스템을 부르지 않아 그대로 시험할 수 있습니다.
public struct PressMachine: Sendable {
    public enum Input: Sendable, Equatable {
        /// `center`는 화면 가장자리를 피해 옮긴 링의 가운데입니다.
        case down(CGPoint, center: CGPoint, trigger: Trigger, eligible: Bool)
        case dragged(CGPoint)
        case up(CGPoint)
        case holdElapsed
        case escape
    }

    /// 지금 들어온 이벤트를 어떻게 할지.
    public enum Disposition: Sendable, Equatable {
        case pass
        case swallow
        /// 아래 앱의 버튼이 눌리지 않게, 좌표를 화면 밖으로 바꿔 전달합니다.
        case neutralize
    }

    public enum Effect: Sendable, Equatable {
        case startTimer
        case cancelTimer
        case open(origin: CGPoint, center: CGPoint)
        case aim(Int?)
        /// 가운데에서 놓아 링을 고정합니다.
        case stick
        case run(Int)
        case cancel
    }

    public struct Output: Sendable, Equatable {
        public var disposition: Disposition
        /// 붙잡아 둔 '누름'을 이 이벤트보다 먼저 흘려보냅니다.
        public var releaseHeldDown = false
        public var effects: [Effect] = []

        init(_ disposition: Disposition, _ effects: [Effect] = [], releaseHeldDown: Bool = false) {
            self.disposition = disposition
            self.effects = effects
            self.releaseHeldDown = releaseHeldDown
        }
    }

    enum State: Sendable, Equatable {
        case idle
        case pending(origin: CGPoint, center: CGPoint, held: Bool)
        /// 아래 앱이 가져간 누름. 뗄 때까지 끼어들지 않습니다.
        case passing
        case open(origin: CGPoint, center: CGPoint, slot: Int?, owesUp: Bool)
        /// 누른 채 Esc로 닫음. 손을 뗄 때까지 기다립니다.
        case spent(owesUp: Bool)
        case sticky(center: CGPoint)
        case stickyDown(slot: Int?)
    }

    public var config: PressConfig
    private(set) var state: State = .idle

    public init(config: PressConfig = PressConfig()) { self.config = config }

    public var isIdle: Bool { state == .idle }
    public var isRingVisible: Bool {
        switch state {
        case .open, .sticky, .stickyDown: true
        default: false
        }
    }

    public mutating func reset() { state = .idle }

    /// 누르지 않고 고정된 링을 바로 띄웁니다. 칸을 고른 뒤 이어지는 두 번째 링에 씁니다.
    public mutating func present(center: CGPoint, slots: Int) {
        config.slots = slots
        state = .sticky(center: center)
    }

    public mutating func handle(_ input: Input) -> Output {
        switch (state, input) {
        case let (.idle, .down(point, center, trigger, eligible)):
            guard eligible else { state = .passing; return Output(.pass) }
            if trigger == .middle {
                state = .open(origin: point, center: center, slot: nil, owesUp: false)
                return Output(.swallow, [.open(origin: point, center: center)])
            }
            let held = config.delivery == .holdBack
            state = .pending(origin: point, center: center, held: held)
            return Output(held ? .swallow : .pass, [.startTimer])

        case let (.pending(origin, _, held), .dragged(point)):
            guard hypot(point.x - origin.x, point.y - origin.y) > config.slop else { return Output(held ? .swallow : .pass) }
            state = .passing
            return Output(.pass, [.cancelTimer], releaseHeldDown: held)

        case let (.pending(_, _, held), .up):
            state = .idle
            return Output(.pass, [.cancelTimer], releaseHeldDown: held)

        case let (.pending(origin, center, held), .holdElapsed):
            state = .open(origin: origin, center: center, slot: nil, owesUp: !held)
            return Output(.swallow, [.open(origin: origin, center: center)])

        case (.passing, .up):
            state = .idle
            return Output(.pass)

        case let (.open(origin, center, old, owesUp), .dragged(point)):
            let slot = RingGeometry.slot(from: origin, to: point, count: config.slots)
            state = .open(origin: origin, center: center, slot: slot, owesUp: owesUp)
            return Output(.swallow, slot == old ? [] : [.aim(slot)])

        case let (.open(_, center, slot, owesUp), .up):
            let disposition: Disposition = owesUp ? .neutralize : .swallow
            if let slot { state = .idle; return Output(disposition, [.run(slot)]) }
            state = .sticky(center: center)
            return Output(disposition, [.stick])

        case let (.open(_, _, _, owesUp), .escape):
            state = .spent(owesUp: owesUp)
            return Output(.swallow, [.cancel])

        case let (.spent(owesUp), .up):
            state = .idle
            return Output(owesUp ? .neutralize : .swallow)

        case (.spent, .dragged), (.stickyDown, .dragged):
            return Output(.swallow)

        case let (.sticky(center), .down(point, _, _, _)):
            state = .stickyDown(slot: RingGeometry.hitSlot(center: center, point: point, count: config.slots))
            return Output(.swallow)

        case let (.stickyDown(slot), .up):
            state = .idle
            return Output(.swallow, [slot.map(Effect.run) ?? .cancel])

        case (.sticky, .escape), (.stickyDown, .escape):
            let pressed = state != .idle && { if case .stickyDown = state { true } else { false } }()
            state = pressed ? .spent(owesUp: false) : .idle
            return Output(.swallow, [.cancel])

        case (_, .down):
            // '뗌'을 놓친 뒤 새로 누른 경우. 처음부터 다시 봅니다.
            let wasVisible = isRingVisible
            state = .idle
            var output = handle(input)
            output.effects.insert(contentsOf: wasVisible ? [.cancelTimer, .cancel] : [.cancelTimer], at: 0)
            return output

        default:
            return Output(.pass)
        }
    }
}
