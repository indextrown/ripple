import SwiftUI

@main struct RippleApp: App {
    @NSApplicationDelegateAdaptor private var delegate: Delegate

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: delegate.model)
        } label: {
            Image(delegate.model.keepAwake.isAwake ? "MenuOn" : "Menu").accessibilityLabel("Ripple")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let model = AppModel()

    func applicationDidFinishLaunching(_ note: Notification) {
        #if DEBUG
        if SelfTest.requested { return SelfTest.start(model) }
        #endif
        if askedToMove() { return NSApp.terminate(nil) }
        model.launch()
        model.updater.start()
        model.updater.tellIfUpdated()
        if !model.preferences.onboarded || !model.trusted { model.showOnboarding() }
    }

    /// 디스크 이미지나 다운로드 폴더에서 바로 열면 도우미와 업데이트가 동작하지 않습니다.
    private func askedToMove() -> Bool {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix("/Volumes/") || path.contains("/AppTranslocation/") else { return false }
        let alert = NSAlert()
        alert.messageText = "Ripple을 응용 프로그램 폴더로 옮겨 주세요"
        alert.informativeText = "디스크 이미지 안의 Ripple을 ‘응용 프로그램’으로 끌어다 놓은 뒤, 거기에서 열어 주세요."
        alert.addButton(withTitle: "확인")
        NSApp.activate()
        alert.runModal()
        return true
    }

    /// 앱을 다시 열면(Finder, Spotlight) 설정을 보여 줍니다. Dock 아이콘이 없어서 다른 입구가 필요합니다.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if model.preferences.onboarded { model.showSettings() } else { model.showOnboarding() }
        return false
    }

    /// 켜 둔 채로 끝내지 않습니다.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard model.keepAwake.isOn else { return .terminateNow }
        Task { await model.keepAwake.turnOff(); app.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}
