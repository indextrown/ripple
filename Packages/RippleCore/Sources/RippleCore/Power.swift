import CoreGraphics
import Foundation
import IOKit
import IOKit.ps

/// 맥의 전원 상태를 읽기만 합니다.
public enum Power {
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

    public static func beat() -> Heartbeat {
        func seconds(_ clock: clockid_t) -> Double { Double(clock_gettime_nsec_np(clock)) / 1e9 }
        let b = battery()
        return Heartbeat(time: .now, continuous: seconds(CLOCK_MONOTONIC_RAW), awake: seconds(CLOCK_UPTIME_RAW),
                         lidClosed: lidClosed, battery: b.level, onPower: b.onPower, sleepDisabled: sleepDisabled,
                         thermal: ProcessInfo.processInfo.thermalState.rawValue, locked: screenLocked)
    }
}
