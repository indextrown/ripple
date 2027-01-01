import Foundation

/// 시험하는 동안 몇 초마다 남기는 기록 한 줄.
public struct Heartbeat: Codable, Sendable, Equatable {
    public var time: Date
    /// 맥이 잠든 동안에도 가는 시계(초).
    public var continuous: Double
    /// 맥이 잠들면 멈추는 시계(초). 두 시계의 차이가 곧 잠든 시간입니다.
    public var awake: Double
    public var lidClosed: Bool
    public var battery: Int?
    public var onPower: Bool
    public var sleepDisabled: Bool
    public var thermal: Int
    public var locked: Bool
    /// 맥을 켠 뒤로 잠든 시간(초).
    public var asleep: Double { continuous - awake }

    public init(time: Date, continuous: Double, awake: Double, lidClosed: Bool, battery: Int?, onPower: Bool, sleepDisabled: Bool, thermal: Int, locked: Bool) {
        self.time = time
        self.continuous = continuous
        self.awake = awake
        self.lidClosed = lidClosed
        self.battery = battery
        self.onPower = onPower
        self.sleepDisabled = sleepDisabled
        self.thermal = thermal
        self.locked = locked
    }
}

public struct LidReport: Codable, Sendable, Equatable {
    public enum Verdict: String, Codable, Sendable { case passed, slept, lidNeverClosed, tooShort }

    public var verdict: Verdict
    public var total: Double
    public var lidClosed: Double
    public var asleep: Double
    public var longestGap: Double
    public var batteryUsed: Int?
    public var hottest: Int

    /// `needed`초 이상 덮개가 닫혀 있었고 그동안 잠들지 않았으면 통과입니다.
    public static func make(from beats: [Heartbeat], needed: Double) -> LidReport {
        var closed = 0.0, asleep = 0.0, gap = 0.0
        for (a, b) in zip(beats, beats.dropFirst()) {
            let step = b.continuous - a.continuous
            gap = max(gap, step)
            // 두 시계를 따로 읽어 생기는 작은 차이는 잠든 것으로 세지 않습니다.
            let slept = step - (b.awake - a.awake)
            if slept > 0.5 { asleep += slept }
            if a.lidClosed && b.lidClosed { closed += step }
        }
        let total = (beats.last?.continuous ?? 0) - (beats.first?.continuous ?? 0)
        let levels = beats.compactMap(\.battery)
        let verdict: Verdict = asleep > 0 ? .slept : closed == 0 ? .lidNeverClosed : closed < needed ? .tooShort : .passed
        return LidReport(verdict: verdict, total: total, lidClosed: closed, asleep: asleep, longestGap: gap,
                         batteryUsed: levels.isEmpty ? nil : levels.first! - levels.last!,
                         hottest: beats.map(\.thermal).max() ?? 0)
    }

    public var title: String { asleep > 0 ? "덮개를 닫은 동안 잠들었습니다" : "덮개를 닫은 \(Words.time(total)) 동안 켜져 있었습니다" }
    public var detail: String {
        if asleep > 0 { return "\(Words.time(total)) 가운데 \(Words.time(asleep))" }
        return batteryUsed.map { $0 > 0 ? "배터리 \($0)% 사용" : "" } ?? ""
    }
}

public enum Words {
    /// 45초, 12분, 4시간 39분
    public static func time(_ seconds: Double) -> String {
        let s = Int(seconds), hours = s / 3600, minutes = s % 3600 / 60
        if hours > 0 { return minutes > 0 ? "\(hours)시간 \(minutes)분" : "\(hours)시간" }
        return minutes > 0 ? "\(minutes)분" : "\(s)초"
    }
}
