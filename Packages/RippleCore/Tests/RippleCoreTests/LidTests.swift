import Foundation
import Testing
@testable import RippleCore

private func beat(_ t: Double, awake: Double? = nil, closed: Bool = true, battery: Int? = 80) -> Heartbeat {
    Heartbeat(time: Date(timeIntervalSince1970: t), continuous: t, awake: awake ?? t, lidClosed: closed, battery: battery, onPower: false, sleepDisabled: true, thermal: 0, locked: false)
}

@Suite struct LidReportTests {
    @Test func passesWhenAwakeForLongEnough() {
        let r = LidReport.make(from: stride(from: 0.0, through: 600, by: 10).map { beat($0, battery: 80 - Int($0 / 200)) }, needed: 600)
        #expect(r.verdict == .passed && r.lidClosed == 600 && r.asleep == 0 && r.longestGap == 10 && r.batteryUsed == 3)
    }

    @Test func noticesSleepEvenIfTheGapLooksSmall() {
        let r = LidReport.make(from: [beat(0), beat(10), beat(40, awake: 12), beat(50, awake: 22)], needed: 10)
        #expect(r.verdict == .slept && r.asleep == 28)
    }

    @Test func doesNotPassWithoutClosingTheLid() {
        #expect(LidReport.make(from: [beat(0, closed: false), beat(900, closed: false)], needed: 60).verdict == .lidNeverClosed)
        #expect(LidReport.make(from: [beat(0), beat(30)], needed: 60).verdict == .tooShort)
        #expect(LidReport.make(from: [], needed: 60).verdict == .lidNeverClosed)
    }
}
