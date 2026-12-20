import Foundation
import RippleCore

/// 관리자 권한으로 도는 작은 도우미. 잠자기 막기를 켜고 끄는 일만 합니다.
final class Service: NSObject, NSXPCListenerDelegate, RippleHelperProtocol, @unchecked Sendable {
    private let keeper = AwakeKeeper(
        world: .init(
            setSleepDisabled: { on in
                let p = Process()
                p.executableURL = URL(filePath: "/usr/bin/pmset")
                p.arguments = ["-a", "disablesleep", on ? "1" : "0"]
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return false }
                p.waitUntilExit()
                return p.terminationStatus == 0
            },
            isSleepDisabled: { Power.sleepDisabled },
            now: { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9 },
            power: { let b = Power.battery(); return (b.level, b.onPower, ProcessInfo.processInfo.thermalState.rawValue) }
        ),
        marker: URL(filePath: "/Library/Application Support/\(HelperLink.appID)/restore")
    )
    private let queue = DispatchQueue(label: "ripple.helper")
    private var connections = 0
    private var idleSince = Date.now
    private lazy var timer = DispatchSource.makeTimerSource(queue: queue)

    func start() {
        keeper.recover()
        timer.schedule(deadline: .now() + 3, repeating: 3)
        timer.setEventHandler { [self] in
            keeper.tick()
            if keeper.isActive || connections > 0 { idleSince = .now }
            // 할 일이 없으면 물러납니다. 앱이 부르면 launchd가 다시 켭니다.
            else { keeper.recover(); if idleSince.timeIntervalSinceNow < -60 { exit(0) } }
        }
        timer.resume()
    }

    func restoreAndExit() -> Never {
        keeper.end(.asked)
        exit(0)
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let requirement = HelperLink.requirement(for: HelperLink.appID) else { return false }
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: RippleHelperProtocol.self)
        connection.exportedObject = self
        queue.sync { connections += 1 }
        connection.invalidationHandler = { [self] in
            // 앱이 사라지면 기다리지 않고 바로 되돌립니다.
            queue.async { [self] in connections -= 1; if connections == 0 { keeper.end(.silent) } }
        }
        connection.resume()
        return true
    }

    func begin(seconds: Int, batteryFloor: Int, reply: @escaping @Sendable (String?) -> Void) {
        queue.async { [self] in reply(keeper.begin(.init(seconds: seconds, batteryFloor: batteryFloor))) }
    }
    func renew(reply: @escaping @Sendable (Bool, Int, String?) -> Void) {
        queue.async { [self] in let r = keeper.renew(); reply(r.active, r.remaining, r.ending) }
    }
    func end(reply: @escaping @Sendable () -> Void) { queue.async { [self] in keeper.end(.asked); reply() } }
    func version(reply: @escaping @Sendable (String) -> Void) {
        reply(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "")
    }
    func retire(reply: @escaping @Sendable () -> Void) {
        queue.async { [self] in keeper.end(.asked); reply(); queue.asyncAfter(deadline: .now() + 0.3) { exit(0) } }
    }
}

let service = Service()
service.start()

// launchd가 끄거나 맥이 꺼질 때도 되돌립니다.
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
termination.setEventHandler { service.restoreAndExit() }
termination.resume()

let listener = NSXPCListener(machServiceName: HelperLink.helperID)
listener.delegate = service
listener.resume()
dispatchMain()
