import AppKit
import KkukCore
import SwiftUI
import UniformTypeIdentifiers

/// 칸을 골랐을 때 실제로 할 일.
@MainActor final class Actions {
    let slots = Slots()
    let hud = HUD()
    private let lid: LidTest
    private var recent: [pid_t] = []
    private var editor: NSWindow?

    init(lid: LidTest) {
        self.lid = lid
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
            MainActor.assumeIsolated { self?.recent.removeAll { $0 == pid }; self?.recent.insert(pid, at: 0) }
        }
        lid.onKeepEnded = { [hud] restored in
            if restored { hud.show("laptopcomputer", "덮개 켜두기 꺼짐", "이제 덮개를 닫으면 잠듭니다") }
            else { hud.show("exclamationmark.triangle", "잠자기 설정을 되돌리지 못했습니다", "꾹 시험 창에서 되돌리기를 눌러 주세요", seconds: 8) }
        }
        lid.onKeepBegan = { [hud] in hud.show("laptopcomputer", "덮개 켜두기 켜짐", "1시간 뒤나 배터리 20%에서 꺼집니다") }
    }

    var ringItems: [RingItem] {
        slots.list.enumerated().map { RingItem(id: $0.offset, name: $0.element == .lid && lid.isKeeping ? "덮개 켜두기 끄기" : $0.element.name, symbol: $0.element.symbol, icon: $0.element.icon, on: $0.element == .lid && lid.isKeeping) }
    }

    /// 최근에 쓴 순서로, 지금 쓰는 앱은 빼고 여덟 개까지.
    func runningApps() -> [NSRunningApplication] {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        func rank(_ a: NSRunningApplication) -> Int { recent.firstIndex(of: a.processIdentifier) ?? .max }
        return Array(NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != front && $0.processIdentifier != getpid() }
            .sorted { rank($0) < rank($1) }.prefix(8))
    }

    func run(_ slot: Slot, at index: Int) {
        switch slot {
        case .lid:
            lid.toggleKeep()
        case .switcher: break // 두 번째 링은 PressLab이 띄웁니다
        case .edit: edit()
        case .empty: pick(index)
        case let .open(path):
            guard FileManager.default.fileExists(atPath: path) else {
                return hud.show("questionmark.folder", "\(slot.name.replacingOccurrences(of: " 열기", with: "")) 앱이나 폴더가 없습니다", "칸 바꾸기에서 다시 골라 주세요", seconds: 4)
            }
            NSWorkspace.shared.open(URL(filePath: path), configuration: .init()) { [weak self] _, error in
                let failed = error != nil
                Task { @MainActor in if failed { self?.hud.show("exclamationmark.triangle", "열지 못했습니다", slot.name, seconds: 4) } }
            }
        case .merge:
            choose(.pdf, many: true, prompt: "합치기", message: "합칠 PDF를 두 개 이상 고르세요. 이름 순서로 합칩니다.") { [weak self] files, _ in
                guard files.count > 1 else { self?.hud.show("doc", "두 개 이상 골라 주세요"); return }
                let sorted = files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                self?.work("doc.badge.plus", "합치는 중") { let r = try PDFTools.merge(sorted); return (r.url, "PDF를 합쳤습니다", "\(files.count)개, \(r.pages)쪽") }
            }
        case .gather:
            choose(.pdf, many: false, prompt: "모으기", message: "한 장에 여러 쪽을 모을 PDF를 고르세요.", perSheet: true) { [weak self] files, per in
                guard let file = files.first else { return }
                self?.work("square.grid.3x2", "모으는 중") { let r = try PDFTools.gather(file, per: per); return (r.url, "\(per)분할했습니다", "\(r.sheets)장으로 모았습니다") }
            }
        case .images:
            choose(.pdf, many: false, prompt: "이미지로 저장", message: "쪽마다 PNG로 저장할 PDF를 고르세요.") { [weak self] files, _ in
                guard let file = files.first else { return }
                self?.work("photo", "저장하는 중") { let r = try PDFTools.images(file); return (r.folder, "이미지로 저장했습니다", "\(r.count)장") }
            }
        }
    }

    /// 마우스를 읽는 일이 밀리지 않게 파일 작업은 뒤에서 합니다.
    private func work(_ symbol: String, _ doing: String, _ job: @escaping @Sendable () throws -> (URL, String, String)) {
        hud.show(symbol, doing, seconds: 600)
        Task {
            let result = await Task.detached(priority: .userInitiated) { Result { try job() } }.value
            switch result {
            case let .success((url, title, detail)):
                hud.show(symbol, title, detail)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            case let .failure(error):
                hud.show("exclamationmark.triangle", error.localizedDescription, seconds: 5)
            }
        }
    }

    private func choose(_ type: UTType, many: Bool, prompt: String, message: String, perSheet: Bool = false, done: @escaping @MainActor ([URL], Int) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [type]
        panel.allowsMultipleSelection = many
        panel.prompt = prompt
        panel.message = message
        let picker = NSSegmentedControl(labels: ["2분할", "4분할", "6분할"], trackingMode: .selectOne, target: nil, action: nil)
        picker.selectedSegment = 2
        if perSheet {
            let box = NSView(frame: NSRect(x: 0, y: 0, width: 260, height: 44))
            picker.frame = NSRect(x: 10, y: 9, width: 240, height: 26)
            box.addSubview(picker)
            panel.accessoryView = box
            panel.isAccessoryViewDisclosed = true
        }
        NSApp.activate()
        panel.begin { response in
            guard response == .OK else { return }
            done(panel.urls, [2, 4, 6][picker.selectedSegment])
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

    func edit() {
        if editor == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SlotEditor(slots: slots) { [weak self] in self?.pick($0) }))
            w.title = "칸 바꾸기"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            editor = w
        }
        NSApp.activate()
        editor?.makeKeyAndOrderFront(nil)
    }
}
