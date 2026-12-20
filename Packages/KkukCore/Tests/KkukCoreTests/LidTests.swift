import Foundation
import Testing
@testable import KkukCore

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

/// 가짜 pmset으로 감시 스크립트를 실제로 돌립니다. 맥 설정은 바뀌지 않습니다.
@Suite struct WatchdogTests {
    final class Bench {
        let dir = FileManager.default.temporaryDirectory.appending(path: "kkuk \"dog\" \(UUID().uuidString)")
        let owner = Process()
        let dog = Process()
        var calls: [String] { (try? String(contentsOf: dir.appending(path: "calls"), encoding: .utf8))?.split(separator: "\n").map(String.init) ?? [] }

        init(battery: String = "Now drawing from 'AC Power' 80%;", seconds: Int = 60, stale: Int = 30, viaAppleScript: Bool = false) throws {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let fake = dir.appending(path: "pmset")
            try "#!/bin/sh\ncase \"$1\" in -g) echo \"\(battery)\";; *) echo \"$*\" >> '\(dir.path(percentEncoded: false))/calls';; esac\n".write(to: fake, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path(percentEncoded: false))
            owner.executableURL = URL(filePath: "/bin/sleep"); owner.arguments = ["60"]
            try owner.run()
            let w = Watchdog(owner: owner.processIdentifier, directory: dir, seconds: seconds, batteryFloor: 20, tick: 1, staleAfter: stale)
            try Data().write(to: w.beatFile)
            let script = Watchdog.script(pmset: "'\(fake.path(percentEncoded: false))'")
            dog.executableURL = URL(filePath: viaAppleScript ? "/usr/bin/osascript" : "/bin/sh")
            dog.arguments = (viaAppleScript ? ["-e", Watchdog.launcher(), script] : ["-c", script, "kkuk"]) + w.arguments
            try dog.run()
        }

        /// 감시가 실제로 시작될 때까지 기다립니다.
        func begins() async {
            let limit = Date().addingTimeInterval(5)
            while calls.isEmpty, Date() < limit { try? await Task.sleep(for: .milliseconds(20)) }
        }

        func ends(within seconds: Double) async -> Bool {
            let limit = Date().addingTimeInterval(seconds)
            while dog.isRunning, Date() < limit { try? await Task.sleep(for: .milliseconds(50)) }
            return !dog.isRunning
        }

        deinit {
            if dog.isRunning { dog.terminate() }
            if owner.isRunning { owner.terminate() }
            try? FileManager.default.removeItem(at: dir)
        }
    }

    private let onThenOff = ["-a disablesleep 1", "-a disablesleep 0"]

    @Test func staysOnUntilAskedToStop() async throws {
        let b = try Bench()
        #expect(await !b.ends(within: 2.5))
        #expect(b.calls == ["-a disablesleep 1"])
        try Data().write(to: b.dir.appending(path: "stop"))
        #expect(await b.ends(within: 4))
        #expect(b.calls == onThenOff)
    }

    /// 앱이 실제로 쓰는 길과 같습니다. 관리자 권한만 빠져 있습니다.
    @Test func worksThroughAppleScript() async throws {
        let b = try Bench(viaAppleScript: true)
        await b.begins()
        #expect(b.calls == ["-a disablesleep 1"])
        try Data().write(to: b.dir.appending(path: "stop"))
        #expect(await b.ends(within: 5))
        #expect(b.calls == onThenOff)
    }

    @Test func restoresWhenTheAppDies() async throws {
        let b = try Bench()
        await b.begins()
        b.owner.terminate(); b.owner.waitUntilExit()
        #expect(await b.ends(within: 4))
        #expect(b.calls == onThenOff)
    }

    @Test func restoresWhenTheAppHangs() async throws {
        let b = try Bench(stale: 1)
        #expect(await b.ends(within: 7))
        #expect(b.calls == onThenOff)
    }

    @Test func restoresAtTheTimeLimit() async throws {
        let b = try Bench(seconds: 2)
        #expect(await b.ends(within: 6))
        #expect(b.calls == onThenOff)
    }

    @Test func restoresOnLowBatteryOnlyWhenUnplugged() async throws {
        let low = try Bench(battery: "Now drawing from 'Battery Power' -InternalBattery-0 20%; discharging;")
        let plugged = try Bench(battery: "Now drawing from 'AC Power' -InternalBattery-0 5%; charging;")
        #expect(await low.ends(within: 4))
        #expect(low.calls == onThenOff)
        #expect(plugged.dog.isRunning)
    }

    @Test func restoresWhenKilledPolitely() async throws {
        let b = try Bench()
        await b.begins()
        b.dog.terminate()
        #expect(await b.ends(within: 4))
        #expect(b.calls == onThenOff)
    }
}
