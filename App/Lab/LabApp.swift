import KkukCore
import SwiftUI

@main struct LabApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        Window("꾹 시험", id: "lab") { LabView(press: delegate.press, lid: delegate.lid) }
            .windowResizability(.contentSize)
        MenuBarExtra("꾹", systemImage: "circle.circle") { MenuItems(actions: delegate.press.actions) }
    }
}

private struct MenuItems: View {
    let actions: Actions
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("시험 창 열기") { openWindow(id: "lab"); NSApp.activate() }
        Button("칸 바꾸기") { actions.edit() }
        Divider()
        Button("꾹 끝내기") { NSApp.terminate(nil) }
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let lid = LidTest()
    private(set) lazy var press = PressLab(lid: lid)

    func applicationDidFinishLaunching(_ note: Notification) {
        if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        press.refresh()
        Task { while true { try? await Task.sleep(for: .seconds(2)); press.refresh() } }
        if CommandLine.arguments.contains("--selftest") { Task { await runSelfTest() } }
    }

    /// 창을 닫아도 링은 계속 열립니다. 끝내기는 메뉴 막대에서 합니다.
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { false }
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
            guard var path = ProcessInfo.processInfo.environment["KKUK_SHOT"], let w = press.pad.window else { return }
            if !press.apps.isEmpty { path = path.replacingOccurrences(of: ".png", with: "-apps.png") }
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
