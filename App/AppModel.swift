import AppKit
import RippleCore
import ServiceManagement
import SwiftUI

/// 링에서 고른 일을 실제 기능으로 잇는 곳.
@MainActor @Observable final class AppModel {
    let preferences = Preferences()
    let slots = Slots()
    let keepAwake: KeepAwake
    let updater: Updater
    @ObservationIgnored let hud = HUD()
    @ObservationIgnored let windows = Windows()
    @ObservationIgnored let ring = RingPanel()
    @ObservationIgnored private(set) var engine: PressEngine!

    private(set) var trusted = AXIsProcessTrusted()
    private(set) var listening = false
    /// 첫 실행에서 링을 한 번 열어 봤는지
    private(set) var ringOpened = false
    /// 두 번째 링에 떠 있는 앱들. 비어 있으면 첫 번째 링입니다.
    @ObservationIgnored private(set) var apps: [NSRunningApplication] = []
    @ObservationIgnored private var presenting = false
    @ObservationIgnored private var recent: [pid_t] = []
    @ObservationIgnored private var jobs: [String: PDFJob] = [:]
    @ObservationIgnored var observe: (PressMachine.Effect) -> Void = { _ in }
    /// 자동 시험에서 칸의 실제 동작만 막을 때 씁니다.
    @ObservationIgnored var dryRun = false

    init() {
        keepAwake = KeepAwake(preferences: preferences)
        updater = Updater(preferences: preferences)
        engine = PressEngine { [weak self] in self?.receive($0) }
        let show: (String, String, String) -> Void = { [hud] in hud.show($0, $1, $2, seconds: $0.contains("exclamation") ? 5 : 2.6) }
        let tell: (String, String, String) -> Void = { [hud] in hud.tell($0, $1, $2) }
        hud.canBeSeen = { !Power.screenLocked && Power.screenOn && (!Power.lidClosed || Power.otherScreen) }
        keepAwake.notify = show
        keepAwake.tell = tell
        keepAwake.askApproval = { [weak self] in self?.explainHelper() }
        updater.notify = tell
        updater.isBusy = { [weak self] in self.map { $0.keepAwake.isOn || $0.jobs.values.contains(where: \.working) } ?? false }
    }

    func launch() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                guard let self, let pid else { return }
                self.recent.removeAll { $0 == pid }
                self.recent.insert(pid, at: 0)
                self.configure()
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.configure() } }
        // 잠금을 풀면 미뤄 둔 알림을 보여 줍니다. 바탕화면이 나타날 틈을 둡니다.
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in try? await Task.sleep(for: .seconds(1)); self?.refresh() }
        }
        configure()
        refresh()
        Task { [weak self] in
            while let self {
                try? await Task.sleep(for: .seconds(2))
                self.refresh()
            }
        }
        Task { await keepAwake.replaceOldHelper() }
    }

    /// 설정, 화면, 앞에 있는 앱이 바뀔 때마다 마우스 쪽에 알립니다.
    func configure() {
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let p = preferences, screens = Screens.usable, excluded = front.map(p.excluded.contains) ?? false
        let (left, middle, side, option, hold) = (p.left, p.middle, p.side, p.option, p.hold)
        engine.update { $0 = .init(left: left, middle: middle, side: side, option: option, hold: hold, excluded: excluded, screens: screens, slots: 8) }
    }

    func refresh() {
        trusted = AXIsProcessTrusted()
        if trusted, !listening { listening = engine.start() }
        if !trusted, listening { engine.stop(); listening = false; ring.hide() }
        if engine.config.screens != Screens.usable { configure() }
        if Power.screenLocked { engine.close() }
        if !keepAwake.isOn { keepAwake.refresh() }
        hud.flush()
    }

    func askAccessibility() { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }

    // MARK: 링

    private var ringItems: [RingItem] {
        slots.list.enumerated().map { i, slot in
            let on = slot == .lid && keepAwake.isAwake
            return RingItem(id: i, name: on ? "덮개 켜두기 끄기" : slot.name, symbol: slot.symbol, icon: slot.icon, on: on)
        }
    }

    private func receive(_ effect: PressMachine.Effect) {
        switch effect {
        case let .open(_, center):
            if presenting { presenting = false } else { apps = [] }
            ringOpened = true
            ring.show(apps.isEmpty ? ringItems : apps.enumerated().map { RingItem(id: $0.offset, name: $0.element.localizedName ?? "앱", icon: $0.element.icon) }, at: center)
            NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
        case let .aim(slot):
            ring.model.aimed = slot
            if slot != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
        case .cancel: ring.hide()
        case let .run(i):
            ring.model.aimed = i
            ring.hide()
            choose(i)
        default: break
        }
        observe(effect)
    }

    private func choose(_ i: Int) {
        if !apps.isEmpty {
            guard apps.indices.contains(i) else { return }
            let app = apps[i]
            apps = []
            if !dryRun { NSApp.yieldActivation(to: app); app.activate() }
            return
        }
        guard slots.list.indices.contains(i) else { return }
        if slots.list[i] == .switcher { return showApps() }
        if !dryRun { run(slots.list[i], at: i) }
    }

    /// 최근에 쓴 순서로, 지금 쓰는 앱은 빼고 여덟 개까지.
    private func showApps() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func rank(_ a: NSRunningApplication) -> Int { recent.firstIndex(of: a.processIdentifier) ?? .max }
        apps = Array(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != front && $0.processIdentifier != getpid() }
            .sorted { rank($0) < rank($1) }.prefix(8))
        if apps.isEmpty { return hud.show("square.on.square", "켜져 있는 다른 앱이 없습니다") }
        presenting = true
        engine.present(slots: apps.count)
    }

    func run(_ slot: Slot, at index: Int) {
        switch slot {
        case .lid: keepAwake.toggle()
        case .switcher: showApps()
        case .edit: showSettings(.slots)
        case .empty: pick(index)
        case .merge: pdf(.merge)
        case .gather: pdf(.gather)
        case .images: pdf(.images)
        case let .link(_, address): if let url = URL(string: address) { NSWorkspace.shared.open(url) }
        case let .open(path):
            guard FileManager.default.fileExists(atPath: path) else {
                return hud.show("questionmark.folder", "‘\(URL(filePath: path).deletingPathExtension().lastPathComponent)’이 없습니다", "칸 바꾸기에서 다시 골라 주세요", seconds: 4)
            }
            NSWorkspace.shared.open(URL(filePath: path), configuration: .init()) { @Sendable [weak self] _, error in
                let failed = error != nil
                Task { @MainActor in if failed { self?.hud.show("exclamationmark.triangle", "열지 못했습니다", slot.name, seconds: 4) } }
            }
        }
    }

    func job(_ kind: PDFJob.Kind) -> PDFJob? { jobs["pdf.\(kind)"] }

    func pdf(_ kind: PDFJob.Kind, files: [URL] = []) {
        let id = "pdf.\(kind)"
        // 작업이 끝나지 않은 창은 그대로 다시 보여 줍니다.
        if let job = jobs[id], job.working || (windows.isVisible(id) && files.isEmpty) { windows.show(id, kind.slot.name) { EmptyView() }; return }
        let job = PDFJob(kind)
        jobs[id] = job
        if !files.isEmpty { job.add(files) }
        windows.show(id, kind.slot.name, near: NSEvent.mouseLocation, floating: true, fresh: true) {
            PDFPanel(job: job) { [weak self] url, title, detail in
                self?.windows.close(id)
                self?.hud.show(kind.slot.symbol, title, detail)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }

    func pick(_ index: Int) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.canChooseDirectories = true
        panel.prompt = "칸에 넣기"
        panel.message = "\(index + 1)번 칸에 넣을 앱이나 폴더를 고르세요."
        NSApp.activate()
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.slots.list[index] = .open(path: url.path(percentEncoded: false))
            self.hud.show("checkmark", "\(index + 1)번 칸에 넣었습니다", self.slots.list[index].name)
        }
    }

    // MARK: 창

    @ObservationIgnored let settingsPage = SettingsPage()
    func showSettings(_ page: SettingsPage.Page = .general) {
        settingsPage.now = page
        windows.show("settings", "Ripple 설정") { SettingsView(model: self, page: settingsPage) }
    }

    func showOnboarding() { windows.show("onboarding", "Ripple 시작하기") { OnboardingView(model: self) } }

    private func explainHelper() {
        let alert = NSAlert()
        alert.messageText = "덮개를 닫아도 켜 두려면 도우미를 허락해 주세요"
        alert.informativeText = "맥의 잠자기 설정은 관리자만 바꿀 수 있어서, 그 일만 하는 작은 도우미가 필요합니다. 시스템 설정의 ‘백그라운드에서 허용’에서 Ripple을 켜 주세요."
        alert.addButton(withTitle: "시스템 설정 열기")
        alert.addButton(withTitle: "나중에")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn { keepAwake.installHelper() }
    }

    // MARK: 지우기

    /// 도우미와 바꾼 설정을 모두 되돌린 뒤, 앱을 휴지통에 넣습니다.
    func uninstall() {
        let alert = NSAlert()
        alert.messageText = "Ripple을 지울까요?"
        alert.informativeText = "덮개 켜두기를 끄고, 도우미와 설정을 지운 뒤 앱을 휴지통에 넣습니다. 만든 PDF와 이미지는 그대로 남습니다."
        alert.addButton(withTitle: "지우기").hasDestructiveAction = true
        alert.addButton(withTitle: "취소")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            await keepAwake.removeHelper()
            try? await SMAppService.mainApp.unregister()
            let id = HelperLink.appID
            UserDefaults.standard.removePersistentDomain(forName: id)
            for folder in ["Caches", "HTTPStorages"] { try? FileManager.default.removeItem(at: .libraryDirectory.appending(path: "\(folder)/\(id)")) }
            // ‘손쉬운 사용’ 목록에서도 지웁니다.
            let tcc = Process()
            tcc.executableURL = URL(filePath: "/usr/bin/tccutil")
            tcc.arguments = ["reset", "Accessibility", id]
            try? tcc.run()
            _ = try? await NSWorkspace.shared.recycle([Bundle.main.bundleURL])
            NSApp.terminate(nil)
        }
    }
}
