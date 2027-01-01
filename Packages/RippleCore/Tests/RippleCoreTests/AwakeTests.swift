import Foundation
import Testing
@testable import RippleCore

/// 가짜 맥. 실제 설정은 바뀌지 않습니다.
private final class FakeMac: @unchecked Sendable {
    var disabled = false, time = 0.0, battery: Int? = 80, onPower = false, thermal = 0, refuses = false
    var log: [Bool] = []
    /// 도우미가 직접 재운 횟수
    var naps = 0
    /// 디스크에 저장된 값. 맥은 이 값을 `lag`번 기다린 뒤에야 반영합니다.
    var saved = false, lag = 0
    let marker = FileManager.default.temporaryDirectory.appending(path: "ripple \(UUID().uuidString)/restore")
    var hasMarker: Bool { FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)) }
    func keeper() -> AwakeKeeper {
        AwakeKeeper(world: .init(setSleepDisabled: { [self] in log.append($0); if refuses { return false }; saved = $0; if lag == 0 { disabled = $0 }; return true },
                                 isSleepDisabled: { [self] in disabled }, now: { [self] in time },
                                 power: { [self] in (battery, onPower, thermal) },
                                 wait: { [self] in if lag > 0 { lag -= 1; if lag == 0 { disabled = saved } } },
                                 sleepIfClosed: { [self] in if !disabled { naps += 1 } }), marker: marker)
    }
    deinit { try? FileManager.default.removeItem(at: marker.deletingLastPathComponent()) }
}

@Suite struct AwakeTests {
    private let hour = AwakeLease.Terms(seconds: 3600, batteryFloor: 20)

    @Test func turnsOnAndBackOff() {
        let mac = FakeMac(), k = mac.keeper()
        #expect(k.begin(hour) == nil && mac.disabled && mac.hasMarker)
        #expect(k.renew().active && k.renew().remaining == 3600)
        k.end(.asked)
        #expect(!mac.disabled && !mac.hasMarker && k.renew().ending == "asked")
    }

    @Test(arguments: [("time", 3600.0, 80, false, 0), ("battery", 5, 20, false, 0), ("heat", 5, 80, false, 2)])
    func endsByItself(why: String, time: Double, battery: Int, onPower: Bool, thermal: Int) {
        let mac = FakeMac(), k = mac.keeper()
        #expect(k.begin(hour) == nil)
        mac.time = time - 1; _ = k.renew(); k.tick()
        #expect(mac.disabled)
        mac.time = time; mac.battery = battery; mac.onPower = onPower; mac.thermal = thermal; _ = k.renew(); k.tick()
        #expect(!mac.disabled && k.renew().ending == why)
    }

    @Test func endsWhenTheAppGoesSilent() {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour)
        mac.time = 29; k.tick(); #expect(mac.disabled)
        mac.time = 31; k.tick(); #expect(!mac.disabled && mac.naps == 1, "앱이 없으니 도우미가 재웁니다")
    }

    /// 앱이 살아 있으면 쓰는 사람이 있는지 아는 앱이 재웁니다.
    @Test func leavesSleepingToTheAppWhenItIsAlive() {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour); mac.battery = 20; _ = k.renew(); k.tick()
        #expect(!mac.disabled && mac.naps == 0)
        mac.battery = 80; _ = k.begin(hour); k.clear()
        #expect(mac.naps == 0)
    }

    @Test func unlimitedNeedsPower() {
        let mac = FakeMac(), k = mac.keeper(), forever = AwakeLease.Terms(seconds: 0, batteryFloor: 20)
        #expect(k.begin(forever) != nil && mac.log.isEmpty)
        mac.onPower = true
        #expect(k.begin(forever) == nil && k.renew().remaining == -1)
        mac.time = 90_000; _ = k.renew(); k.tick(); #expect(mac.disabled)
        mac.onPower = false; mac.time += 30; _ = k.renew(); k.tick(); #expect(!mac.disabled && k.renew().ending == "unplugged")
    }

    /// 접촉이 나빠 1초만 끊기거나 플러그를 옮겨 꽂아도 이어집니다. 배터리 기준도 같습니다.
    @Test(arguments: [0, 3600]) func aBriefPowerDropIsNotUnplugging(seconds: Int) {
        let mac = FakeMac(), k = mac.keeper()
        (mac.onPower, mac.battery) = (true, 15)
        #expect(k.begin(.init(seconds: seconds, batteryFloor: 20)) == nil)
        for drop in [1.0, 29, 1] {
            mac.time += 60; mac.onPower = true; _ = k.renew(); k.tick()
            mac.time += drop; mac.onPower = false; _ = k.renew(); k.tick()
            #expect(mac.disabled, "\(drop)초 끊김")
        }
        mac.time += 30; _ = k.renew(); k.tick()
        #expect(!mac.disabled && k.renew().ending == (seconds == 0 ? "unplugged" : "battery"))
    }

    @Test func recoversAfterACrash() {
        let mac = FakeMac()
        _ = mac.keeper().begin(hour)
        // 맥이 갑자기 꺼졌다 켜진 셈입니다.
        let next = mac.keeper(); next.recover()
        #expect(!mac.disabled && !mac.hasMarker)
        next.recover(); #expect(mac.log == [true, false])
    }

    /// 부팅 직후에는 저장된 ‘켜짐’이 아직 반영되지 않아 꺼짐으로 읽힙니다. 그래도 저장된 값을 되돌려야 합니다.
    @Test func recoversEvenBeforeMacOSAppliesTheSavedValue() {
        let mac = FakeMac()
        _ = mac.keeper().begin(hour)
        mac.disabled = false
        mac.keeper().recover()
        mac.disabled = mac.saved
        #expect(!mac.disabled && !mac.hasMarker)
    }

    @Test func waitsForMacOSToApplyTheValue() {
        let mac = FakeMac(), k = mac.keeper()
        mac.lag = 5; #expect(k.begin(hour) == nil && mac.disabled)
        mac.lag = 5; k.end(.asked); #expect(!mac.disabled && !mac.hasMarker)
    }

    @Test func turnsOffASettingThatWasAlreadyOn() {
        let mac = FakeMac(); mac.disabled = true
        let k = mac.keeper(); _ = k.begin(hour); k.end(.asked)
        #expect(!mac.disabled && !mac.hasMarker)
    }

    /// 켜진 채 남은 설정은 배터리가 없어도 끌 수 있어야 합니다.
    @Test func clearsALeftoverOnLowBattery() {
        let mac = FakeMac(); mac.disabled = true; mac.battery = 5
        let k = mac.keeper()
        #expect(k.begin(hour) != nil)
        k.end(.silent); #expect(mac.disabled, "직접 끄지 않으면 남의 설정은 건드리지 않습니다")
        k.clear(); #expect(!mac.disabled && k.renew().ending == "asked")
    }

    @Test func triesAgainWhenRestoringFails() {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour)
        mac.refuses = true; k.end(.asked); #expect(mac.disabled && mac.hasMarker)
        mac.refuses = false; k.recover(); #expect(!mac.disabled && !mac.hasMarker)
    }

    @Test func saysSoWhenMacOSRefuses() {
        let mac = FakeMac(); mac.refuses = true
        let k = mac.keeper()
        #expect(k.begin(hour) != nil && !k.isActive)
    }

    @Test func beginningAgainOnlyChangesTheTerms() {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour); mac.time = 100
        _ = k.begin(.init(seconds: 7200, batteryFloor: 20))
        #expect(mac.log == [true] && k.renew().remaining == 7200)
        k.end(.asked); #expect(!mac.disabled)
    }

    @Test func changingTheBatteryFloorKeepsTheClock() {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour); mac.time = 1000
        #expect(k.begin(.init(seconds: 3600, batteryFloor: 50)) == nil && k.renew().remaining == 2600)
        mac.battery = 50; k.tick(); #expect(!mac.disabled && k.renew().ending == "battery")
    }

    /// 예전에는 ‘켜지 못했습니다’라고 하고 예전 조건으로 계속 켜 두었습니다.
    @Test(arguments: [(3600, 90, "battery"), (0, 20, "unplugged")])
    func changingToTermsAlreadyReachedTurnsItOff(seconds: Int, floor: Int, why: String) {
        let mac = FakeMac(), k = mac.keeper()
        _ = k.begin(hour); mac.time = 10
        #expect(k.begin(.init(seconds: seconds, batteryFloor: floor)) != nil)
        #expect(!mac.disabled && !k.isActive && k.renew().ending == why && !mac.hasMarker)
    }
}
