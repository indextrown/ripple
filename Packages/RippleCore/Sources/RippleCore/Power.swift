import CoreGraphics
import Foundation
import IOKit
import IOKit.ps
import IOKit.pwr_mgt

/// 맥의 전원과 화면 상태를 읽습니다. 바꾸는 것은 `pmset`뿐입니다.
public enum Power {
    /// macOS의 전원 도구를 실행하고, 해냈는지 돌려줍니다.
    public static func pmset(_ arguments: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(filePath: "/usr/bin/pmset")
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }

    public static func rootDomain(_ key: String) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool ?? false
    }

    public static var lidClosed: Bool { rootDomain("AppleClamshellState") }
    public static var sleepDisabled: Bool { rootDomain("SleepDisabled") }

    public static func battery() -> (level: Int?, onPower: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (nil, true) }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            return (d[kIOPSCurrentCapacityKey] as? Int, d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
        }
        return (nil, true)
    }

    public static var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private static var displays: [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return Array(ids.prefix(Int(n)))
    }

    public static var screenOn: Bool { displays.contains { CGDisplayIsAsleep($0) == 0 } }
    /// 내장 화면이 아닌 화면. 외부 모니터와, 원격 제어 앱이 만든 가상 화면입니다.
    public static var otherScreen: Bool { displays.contains { CGDisplayIsBuiltin($0) == 0 } }

    /// 마우스나 키보드를 마지막으로 쓴 뒤 지난 시간(초). 원격 제어 앱이 대신 누른 것도 셉니다.
    public static var idle: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    /// 화면을 끄지 말라고 한 앱이 있는지. 영상을 틀었거나 원격으로 보는 중입니다.
    public static var screenHeld: Bool {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&found) == kIOReturnSuccess, let all = found?.takeRetainedValue() as? [NSNumber: [[String: Any]]] else { return false }
        return all.values.joined().contains { a in
            guard (a[kIOPMAssertionLevelKey] as? Int ?? 0) > 0 else { return false }
            // macOS의 ‘화면 공유’는 화면이 아니라 맥만 깨워 두어서 이름으로 찾습니다.
            return [kIOPMAssertPreventUserIdleDisplaySleep, kIOPMAssertionTypeNoDisplaySleep].contains(a[kIOPMAssertionTypeKey] as? String ?? "") || a["Process Name"] as? String == "screensharingd"
        }
    }

    public static func beat() -> Heartbeat {
        func seconds(_ clock: clockid_t) -> Double { Double(clock_gettime_nsec_np(clock)) / 1e9 }
        let b = battery()
        return Heartbeat(time: .now, continuous: seconds(CLOCK_MONOTONIC_RAW), awake: seconds(CLOCK_UPTIME_RAW),
                         lidClosed: lidClosed, battery: b.level, onPower: b.onPower, sleepDisabled: sleepDisabled,
                         thermal: ProcessInfo.processInfo.thermalState.rawValue, locked: screenLocked)
    }
}
