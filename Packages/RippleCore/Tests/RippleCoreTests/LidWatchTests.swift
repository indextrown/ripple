import Foundation
import Testing
@testable import RippleCore

/// 덮개, 화면, 시계를 마음대로 바꾸는 가짜 맥. 2초마다 한 번씩 봅니다.
private struct FakeLid {
    var watch = LidWatch()
    var t = 1000.0, slept = 0.0
    var closed = false, locked = false, screenOn = true, other = false, held = false, battery = 80
    /// 마지막으로 만진 때
    var touched = 1000.0
    var darken = true
    var scene: LidWatch.Scene {
        .init(beat: Heartbeat(time: Date(timeIntervalSince1970: t), continuous: t, awake: t - slept, lidClosed: closed, battery: battery, onPower: false, sleepDisabled: true, thermal: 0, locked: locked),
              screenOn: screenOn, otherScreen: other, held: held, idle: t - touched)
    }

    /// `seconds`초 동안 지켜보고, 그사이 나온 일과 그 시각을 돌려줍니다. 화면을 끄면 잠깁니다.
    mutating func pass(_ seconds: Double, obeys: Bool = true) -> [(after: Double, event: LidWatch.Event)] {
        var seen: [(Double, LidWatch.Event)] = []
        let start = t
        while t < start + seconds {
            t += 2
            guard let e = watch.look(scene, darken: darken) else { continue }
            seen.append((t - start, e))
            if e == .darken, obeys { screenOn = false; locked = true }
        }
        return seen
    }
    mutating func close() { closed = true }
    mutating func open() { (closed, screenOn) = (false, true); touched = t }
    /// 원격으로 붙으면 화면이 켜지고 잠금이 풀리고 가상 화면이 생깁니다.
    mutating func connect(virtualScreen: Bool = true) { (screenOn, locked, other) = (true, false, virtualScreen); touched = t }
    mutating func disconnect() { other = false; held = false }
}

@Suite struct LidWatchTests {
    @Test func turnsTheScreenOffTheMomentTheLidCloses() {
        var m = FakeLid(); _ = m.pass(10)
        m.close()
        let seen = m.pass(3600)
        #expect(seen.map(\.event) == [.darken] && seen[0].after == 2)
    }

    /// 0.1.2까지는 닫아 둔 맥에 원격으로 붙었다 나가면, 잠금이 풀린 채 계속 켜져 있었습니다.
    @Test func locksAgainAfterARemoteSession() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(2200)
        m.connect(); m.held = true
        #expect(m.pass(1440).isEmpty, "원격을 쓰는 동안에는 만지지 않고 보기만 해도 끄지 않습니다")
        m.disconnect()
        let seen = m.pass(4 * 3600)
        #expect(seen.map(\.event) == [.darken] && seen[0].after == 122 && m.locked)
    }

    @Test func closingWhileConnectedWaitsForTheSessionToEnd() {
        var m = FakeLid(); m.other = true; _ = m.pass(10)
        m.close()
        #expect(m.pass(600).isEmpty)
        m.disconnect()
        #expect(m.pass(600).map(\.event) == [.darken])
    }

    /// 원격 앱은 화면부터 켜고 조금 뒤에 가상 화면을 만듭니다. 그 틈에 끄면 접속이 끊깁니다.
    @Test func doesNotFightARemoteAppThatIsJustStarting() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(7200)
        m.screenOn = true
        #expect(m.pass(110).isEmpty)
    }

    /// 가상 화면을 만들지 않는 원격 제어. 만지는 동안은 그대로 두고, 보기만 하면 더 오래 기다립니다.
    @Test func remoteWithoutAVirtualScreen() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(600)
        m.connect(virtualScreen: false)
        for _ in 0..<30 { #expect(m.pass(100).isEmpty); m.touched = m.t }
        m.held = true
        let watching = m.pass(1200)
        #expect(watching.map(\.event) == [.darken] && watching[0].after == 600)
    }

    @Test func aBriefDropKeepsTheSession() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(600)
        m.connect(); m.touched = m.t - 900
        #expect(m.pass(300).isEmpty)
        m.other = false; #expect(m.pass(60).isEmpty)
        m.other = true; #expect(m.pass(300).isEmpty)
    }

    @Test func leavesTheScreenAloneWhenAskedOrWithAMonitor() {
        var m = FakeLid(); m.darken = false; _ = m.pass(10)
        m.close(); #expect(m.pass(3600).isEmpty)
        m = FakeLid(); m.other = true; _ = m.pass(10)
        m.close(); #expect(m.pass(3600).isEmpty)
    }

    /// 암호를 묻지 않게 해 둔 맥은 화면이 꺼져도 잠기지 않습니다. 꺼진 화면을 자꾸 끄라고 하지 않습니다.
    @Test func doesNotRepeatWhenTheMacNeverLocks() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(4)
        m.locked = false
        #expect(m.pass(3600).isEmpty)
        m.screenOn = true
        #expect(m.pass(110).isEmpty, "원격 앱이 막 켠 화면일 수 있습니다")
        #expect(m.pass(490, obeys: false).map(\.event) == [.darken, .darken, .darken, .darken], "켜진 채면 2분마다 다시 해 봅니다")
    }

    @Test func sleepsAtOnceWhenItEndsWithTheLidClosed() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(5400)
        #expect(m.watch.end(m.scene) != nil && !m.watch.isDone)
        let first = m.pass(4)
        #expect(first.map(\.event) == [.sleep] && first[0].after == 2)
        #expect(m.pass(130).map(\.event) == [.sleep], "잠들지 못했으면 다시 해 봅니다")
        // 잠들었다가 덮개를 닫은 채 잠깐 깬 셈입니다. 다시 재우지 않습니다.
        m.t += 3000; m.slept += 3000
        #expect(m.pass(600).isEmpty && m.watch.isDone)
    }

    @Test func waitsForWhoeverIsUsingItBeforeSleeping() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(600)
        m.connect()
        _ = m.watch.end(m.scene)
        #expect(m.pass(3600).isEmpty && !m.watch.isDone, "쓰는 중에는 끊지 않습니다")
        m.disconnect()
        let seen = m.pass(150)
        #expect(seen.map(\.event) == [.sleep] && seen[0].after == 122)
    }

    @Test func neverSleepsWithAMonitorOrAnOpenLid() {
        var m = FakeLid(); m.other = true; _ = m.pass(10)
        m.close(); _ = m.pass(600)
        _ = m.watch.end(m.scene)
        #expect(m.pass(7200).isEmpty && !m.watch.isDone)
        m.open(); #expect(m.pass(2).isEmpty && m.watch.isDone)
        m = FakeLid(); _ = m.pass(10)
        _ = m.watch.end(m.scene)
        #expect(m.watch.isDone)
    }

    @Test func reportsWhatHappenedWhileClosed() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(2)
        _ = m.pass(4 * 3600 + 39 * 60); m.battery = 48
        m.open()
        guard case let .opened(r)? = m.pass(2).first?.event else { Issue.record("기록이 없음"); return }
        #expect(r.title == "덮개를 닫은 4시간 39분 동안 켜져 있었습니다" && r.detail == "배터리 32% 사용")
        #expect(m.pass(60).isEmpty)
    }

    /// 예전에는 끝난 뒤의 시간까지 더해 ‘660분 가운데 34200초’라고 알렸습니다.
    @Test func timeAfterTheEndIsNotCounted() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(5402)
        let r = m.watch.end(m.scene)
        #expect(r?.title == "덮개를 닫은 1시간 30분 동안 켜져 있었습니다" && r?.asleep == 0)
        m.t += 34_200; m.slept += 34_200
        m.open()
        #expect(m.pass(60).isEmpty && m.watch.isDone)
    }

    @Test func noticesSleepHoweverLongItStaysClosed() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(3 * 86_400)
        m.t += 7200; m.slept += 7200
        _ = m.pass(600)
        m.open()
        guard case let .opened(r)? = m.pass(2).first?.event else { Issue.record("기록이 없음"); return }
        #expect(r.asleep == 7200 && r.detail == "74시간 10분 가운데 2시간")
    }

    @Test func aQuickPeekIsNotReported() {
        var m = FakeLid(); _ = m.pass(10)
        m.close(); _ = m.pass(2)
        m.open(); #expect(m.pass(10).isEmpty)
    }

    @Test(arguments: [(45.9, "45초"), (60, "1분"), (3599, "59분"), (3600, "1시간"), (16_740, "4시간 39분")])
    func wordsForTime(seconds: Double, want: String) { #expect(Words.time(seconds) == want) }
}
