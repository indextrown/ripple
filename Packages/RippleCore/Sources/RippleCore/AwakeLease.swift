import Foundation

/// 잠자기를 막아 두는 약속. 언제 끝내야 하는지만 판단하고, 시스템은 건드리지 않습니다.
public struct AwakeLease: Sendable, Equatable {
    public enum Ending: String, Sendable, Codable, CaseIterable {
        case asked, time, battery, heat, unplugged
        /// 앱이 꺼졌거나 멈춰서 소식이 끊김
        case silent

        public var reason: String {
            switch self {
            case .asked: "직접 껐습니다"
            case .time: "정한 시간이 지났습니다"
            case .battery: "배터리가 정한 만큼 줄었습니다"
            case .heat: "맥이 뜨거워졌습니다"
            case .unplugged: "전원이 빠져 있습니다"
            case .silent: "Ripple이 응답하지 않았습니다"
            }
        }
    }

    public struct Terms: Sendable, Equatable {
        /// 0이면 시간 제한이 없습니다. 이때는 반드시 전원이 연결돼 있어야 합니다.
        public var seconds: Int
        public var batteryFloor: Int
        public init(seconds: Int, batteryFloor: Int) {
            self.seconds = max(0, min(seconds, 24 * 3600))
            self.batteryFloor = max(5, min(batteryFloor, 95))
        }
    }

    public static let grace = 30.0
    /// 충전이 이보다 짧게 끊기면 뺀 것으로 보지 않습니다. 플러그를 옮겨 꽂거나 잠깐 접촉이 나쁠 때 꺼지지 않습니다.
    public static let plugGrace = 30.0
    public private(set) var terms: Terms
    public private(set) var began: Double
    public private(set) var renewed: Double
    /// 마지막으로 전원이 꽂혀 있던 때
    private var plugged: Double?

    public init(_ terms: Terms, now: Double) {
        self.terms = terms
        began = now
        renewed = now
    }

    public mutating func renew(now: Double) { renewed = now }

    /// 켜 둔 채 조건을 바꿉니다. 시간을 새로 골랐을 때만 처음부터 다시 셉니다.
    public mutating func change(to new: Terms, now: Double) {
        if new.seconds != terms.seconds { began = now }
        terms = new
        renewed = now
    }

    public func remaining(now: Double) -> Int? { terms.seconds == 0 ? nil : max(0, Int((began + Double(terms.seconds) - now).rounded(.up))) }

    public mutating func ending(now: Double, battery: Int?, onPower: Bool, thermal: Int) -> Ending? {
        if onPower { plugged = now }
        let onPower = plugged.map { now - $0 < Self.plugGrace } ?? false
        if terms.seconds > 0, now - began >= Double(terms.seconds) { return .time }
        if terms.seconds == 0, !onPower { return .unplugged }
        if !onPower, let battery, battery <= terms.batteryFloor { return .battery }
        if thermal >= ProcessInfo.ThermalState.serious.rawValue { return .heat }
        if now - renewed > Self.grace { return .silent }
        return nil
    }
}
