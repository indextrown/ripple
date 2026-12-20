import KkukCore
import SwiftUI

@main struct LabApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("꾹 시험", id: "lab") { LabView(press: delegate.press, lid: delegate.lid) }
            .windowResizability(.contentSize)
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let press = PressLab()
    let lid = LidTest()

    func applicationDidFinishLaunching(_ note: Notification) {
        if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        press.refresh()
        if CommandLine.arguments.contains("--selftest") { Task { await runSelfTest() } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ note: Notification) { lid.stop() }

    /// 터미널에서 돌릴 때. 결과를 JSON으로 찍고 끝냅니다.
    private func runSelfTest() async {
        try? await Task.sleep(for: .milliseconds(700))
        // 사람이 마우스를 쓰는 중이면 끼어들지 않습니다.
        func busy() -> Bool {
            [CGEventType.mouseMoved, .leftMouseDown, .keyDown].contains { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 2 }
        }
        for _ in 0..<40 where busy() { try? await Task.sleep(for: .milliseconds(500)) }
        if busy() { print("마우스를 쓰는 중이라 시험하지 않았습니다"); fflush(stdout); return NSApp.terminate(nil) }
        await press.selfTest(CommandLine.arguments.contains("--compare") ? Delivery.allCases : [.holdBack]) { [press] in
            guard let path = ProcessInfo.processInfo.environment["KKUK_SHOT"], let w = press.pad.window else { return }
            OwnWindows.save([press.tap.ring.windowNumber, w.windowNumber], to: path)
        }
        struct Out: Encodable { let trusted, running: Bool; let timeouts: Int; let slowestMs: Double; let checks: [PressLab.Check] }
        let e = JSONEncoder()
        e.outputFormatting = .sortedKeys
        let out = Out(trusted: press.trusted, running: press.running, timeouts: press.tap.timeouts, slowestMs: press.tap.slowest * 1000, checks: press.checks)
        if let data = try? e.encode(out) { print(String(decoding: data, as: UTF8.self)) }
        fflush(stdout)
        NSApp.terminate(nil)
    }
}
