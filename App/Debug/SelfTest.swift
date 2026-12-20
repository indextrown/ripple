#if DEBUG
import AppKit
import PDFKit
import os
import RippleCore
import SwiftUI

/// 진짜 버튼과 글 상자. 링을 쓴 뒤 이것들이 건드려지는지 봅니다.
@MainActor private final class Pad: NSView {
    var clicks = 0
    let button = NSButton(title: "이 버튼 위에서 꾹", target: nil, action: nil)
    let check = NSButton(checkboxWithTitle: "체크 상자", target: nil, action: nil)
    let text = NSTextView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        button.target = self
        button.action = #selector(clicked)
        text.string = "이 글 위에서도 꾹 눌러 보세요.\n링이 떠 있는 동안 글이 선택되면 안 됩니다.\n바로 끌면 평소처럼 선택되어야 합니다."
        text.font = .systemFont(ofSize: 14)
        text.isEditable = false
        button.frame = NSRect(x: 130, y: 130, width: 180, height: 36)
        check.frame = NSRect(x: 130, y: 190, width: 160, height: 24)
        text.frame = NSRect(x: 340, y: 128, width: 300, height: 90)
        [button, check, text].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    @objc private func clicked() { clicks += 1 }

    /// 뷰 안의 자리를 CGEvent 좌표로 바꿉니다.
    func global(_ view: NSView, _ dx: CGFloat = 0.5, _ dy: CGFloat = 0.5) -> CGPoint {
        let p = view.convert(NSPoint(x: view.bounds.width * dx, y: view.bounds.height * dy), to: nil)
        return Screens.flip(window?.convertPoint(toScreen: p) ?? .zero)
    }
}

/// Finder처럼 파일을 끌어내는 자리.
@MainActor private final class FileSource: NSView, NSDraggingSource {
    var files: [URL] = []
    private var dragging = false
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { .copy }
    func draggingSession(_ session: NSDraggingSession, endedAt p: NSPoint, operation: NSDragOperation) { dragging = false }
    override func mouseDown(with event: NSEvent) {}
    override func mouseDragged(with event: NSEvent) {
        guard !dragging else { return }
        dragging = true
        beginDraggingSession(with: files.map {
            let item = NSDraggingItem(pasteboardWriter: $0 as NSURL)
            item.setDraggingFrame(bounds, contents: NSWorkspace.shared.icon(forFile: $0.path(percentEncoded: false)))
            return item
        }, event: event, source: self)
    }
}

/// Ripple을 지나 다른 앱으로 가는 마지막 자리에서, 누름이 언제 닿는지 봅니다.
private enum TailTap {
    private static let arrived = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)

    @MainActor static func delayWhileMainIsStuck(at p: CGPoint) async -> Double? {
        let sent = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        arrived.withLock { $0 = nil }
        let thread = Thread {
            let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: 1 << CGEventType.leftMouseUp.rawValue, callback: { _, _, e, _ in
                TailTap.arrived.withLock { $0 = .now }
                return Unmanaged.passUnretained(e)
            }, userInfo: nil)
            guard let tap else { return }
            CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            CFRunLoopRunInMode(.defaultMode, 1.2, false)
            CFMachPortInvalidate(tap)
        }
        thread.start()
        DispatchQueue.global().async {
            usleep(200_000)
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
            usleep(20_000)
            sent.withLock { $0 = .now }
            CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        }
        // 메인 스레드를 일부러 멈춥니다.
        usleep(900_000)
        guard let a = arrived.withLock({ $0 }), let s = sent.withLock({ $0 }) else { return nil }
        return (a - s) / .seconds(1)
    }
}

/// `--selftest`로 켜면 마우스를 몇 초 움직여 실제 앱을 확인하고, 결과를 찍고 끝냅니다.
@MainActor final class SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    private struct Check: Encodable { let name: String, passed: Bool, detail: String }

    private let model: AppModel
    private let pad = Pad(frame: NSRect(x: 0, y: 0, width: 680, height: 330))
    private var window: NSWindow!
    private var log: [PressMachine.Effect] = []
    private var checks: [Check] = []
    private let shots = ProcessInfo.processInfo.environment["RIPPLE_SHOTS"]

    static func start(_ model: AppModel) { let t = SelfTest(model); Task { await t.run() } }
    private init(_ model: AppModel) { self.model = model }

    private func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    private func add(_ name: String, _ ok: Bool, _ detail: String = "") { checks.append(Check(name: name, passed: ok, detail: detail)) }
    private func post(_ type: CGEventType, _ p: CGPoint, count: Int64 = 1) {
        let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: count)
        e?.post(tap: .cghidEventTap)
    }
    private func esc() async { for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }; await wait(120) }
    private func option(_ down: Bool) {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 58, keyDown: down)
        e?.type = .flagsChanged
        e?.flags = down ? .maskAlternate : []
        e?.post(tap: .cghidEventTap)
    }
    private func snap(_ name: String, _ windows: [NSWindow?]) {
        if let shots { OwnWindows.save(windows.compactMap { $0?.windowNumber }, to: "\(shots)/\(name).png") }
    }
    /// 칸 `i` 쪽으로 `r`만큼 떨어진 자리
    private func spot(_ p: CGPoint, _ i: Int, _ r: CGFloat) -> CGPoint {
        let a = Double(i) * .pi / 4 - .pi / 2
        return CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a))
    }
    /// 맨 위가 우리 창일 때만 누릅니다. 다른 앱을 건드리지 않습니다.
    private func gesture(_ from: CGPoint, hold: Int = 560, moves: [CGPoint] = []) async -> Bool {
        guard NSWindow.windowNumber(at: Screens.flip(from), belowWindowWithWindowNumber: 0) == window.windowNumber else { return false }
        post(.mouseMoved, from); await wait(40)
        post(.leftMouseDown, from); await wait(hold)
        for m in moves { post(.leftMouseDragged, m); await wait(25) }
        post(.leftMouseUp, moves.last ?? from); await wait(150)
        return true
    }
    private func clear() { log = []; pad.text.setSelectedRange(NSRange(location: 0, length: 0)); pad.check.state = .off }
    private var runs: [Int] { log.compactMap { if case let .run(i) = $0 { i } else { nil } } }
    private var busy: Bool {
        [CGEventType.mouseMoved, .leftMouseDown, .keyDown].contains { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 2 }
    }

    private func run() async {
        if CommandLine.arguments.contains("--dark") { NSApp.appearance = NSAppearance(named: .darkAqua) }
        if CommandLine.arguments.contains("--light") { NSApp.appearance = NSAppearance(named: .aqua) }
        model.slots.list = Slots.standard
        model.launch()
        model.observe = { [weak self] in self?.log.append($0) }
        model.dryRun = true
        window = NSWindow(contentRect: pad.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "Ripple 자동 시험"
        window.contentView = pad
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.center()
        // 사람이 마우스를 쓰는 중이면 끼어들지 않습니다.
        for _ in 0..<40 where busy { await wait(500) }
        if busy || !model.listening { return finish(busy ? "마우스를 쓰는 중" : "손쉬운 사용 허락 없음") }
        let home = CGEvent(source: nil)?.location ?? .zero
        (model.preferences.left, model.preferences.hold, model.preferences.excluded) = (true, 0.4, [])
        window.orderFrontRegardless()
        NSApp.activate()
        model.configure()
        await wait(500)
        await ringChecks()
        await toolChecks()
        post(.mouseMoved, home)
        finish(nil)
    }

    private func ringChecks() async {
        let b = pad.global(pad.button), c = pad.global(pad.check, 0.2), t = pad.global(pad.text, 0.5, 0.45), w = pad.global(pad.text, 0.05, 0.1)
        func right(_ p: CGPoint, _ d: CGFloat) -> CGPoint { CGPoint(x: p.x + d, y: p.y) }
        let lit: [NSWindow?] = [model.ring.window, window]

        clear(); var n = pad.clicks
        var sent = await gesture(b, hold: 60)
        add("보통 클릭은 그대로", sent && pad.clicks == n + 1)
        clear(); n = pad.clicks
        sent = await gesture(b, moves: [right(b, 20), right(b, 50), right(b, 72)])
        add("버튼 위에서 밀어 고르기", sent && runs == [2] && pad.clicks == n, "고른 칸 \(runs)")
        clear(); n = pad.clicks
        sent = await gesture(b)
        let stuck = log.last == .stick
        post(.mouseMoved, right(b, 72)); await wait(300); snap("ring", lit)
        await esc()
        add("가운데에서 놓으면 고정되고 Esc로 닫힘", sent && stuck && log.last == .cancel && pad.clicks == n)
        clear()
        sent = await gesture(b, moves: [right(b, 60), right(b, 12)])
        let pinned = log.last == .stick
        post(.leftMouseDown, right(b, 72)); await wait(50); post(.leftMouseUp, right(b, 72)); await wait(250)
        add("돌아와 놓아도 고정되고, 눌러서 고르기", sent && pinned && runs == [2])
        clear()
        sent = await gesture(b, moves: [spot(b, 1, 45), spot(b, 1, 72)])
        await wait(350)
        snap("apps", lit)
        let shown = model.ring.model.items.count, second = !model.apps.isEmpty
        await esc()
        add("앱 전환은 두 번째 링", sent && second && log.last == .cancel, "앱 \(shown)개")
        clear()
        sent = await gesture(c, moves: [right(c, 30), right(c, 70)])
        add("체크 상자가 바뀌지 않음", sent && runs == [2] && pad.check.state == .off)
        clear()
        sent = await gesture(t, moves: [right(t, 30), right(t, 70)])
        add("글이 선택되지 않음", sent && runs == [2] && pad.text.selectedRange().length == 0)
        clear()
        for k in 1...2 { post(.leftMouseDown, w, count: Int64(k)); await wait(50); post(.leftMouseUp, w, count: Int64(k)); await wait(50) }
        await wait(120)
        add("더블클릭은 낱말을 고름", (1...6).contains(pad.text.selectedRange().length))
        clear(); await wait(600)
        sent = await gesture(w, hold: 40, moves: (1...5).map { right(w, CGFloat($0) * 16) })
        add("바로 끌면 평소처럼 선택", sent && log.isEmpty && pad.text.selectedRange().length > 0)
        // 앱이 바쁠 때 마우스가 밀리지 않는지
        clear(); n = pad.clicks
        post(.mouseMoved, right(b, 200)); await wait(50)
        let took = await TailTap.delayWhileMainIsStuck(at: right(b, 150))
        add("앱이 멈춰 있어도 클릭이 밀리지 않음", (took ?? 9) < 0.05, took.map { String(format: "%.1fms", $0 * 1000) } ?? "닿지 않음")
        // README에 넣을 사진
        pad.subviews.forEach { $0.isHidden = true }
        pad.wantsLayer = true
        let sky = CAGradientLayer()
        sky.frame = pad.bounds
        sky.colors = [NSColor(red: 0.36, green: 0.72, blue: 0.93, alpha: 1).cgColor, NSColor(red: 0.80, green: 0.91, blue: 0.97, alpha: 1).cgColor, NSColor(red: 1, green: 0.70, blue: 0.48, alpha: 1).cgColor]
        (sky.startPoint, sky.endPoint) = (.zero, CGPoint(x: 1, y: 1))
        pad.layer?.addSublayer(sky)
        let middle = pad.global(pad)
        _ = await gesture(middle)
        post(.mouseMoved, spot(middle, 3, 72)); await wait(350); snap("readme", lit)
        await esc()
        sky.removeFromSuperlayer()
        pad.subviews.forEach { $0.isHidden = false }
        // Option
        model.preferences.option = true; model.configure(); clear()
        post(.mouseMoved, b); await wait(60)
        option(true); await wait(700)
        let byOption = log.contains { if case .open = $0 { true } else { false } }
        post(.mouseMoved, spot(b, 2, 72)); await wait(80); option(false); await wait(200)
        add("Option을 꾹 눌러 열고, 놓아서 고르기", byOption && runs == [2], "고른 칸 \(runs)")
        model.preferences.option = false
        // 제외한 앱
        model.preferences.excluded = [Bundle.main.bundleIdentifier ?? ""]; model.configure(); clear(); n = pad.clicks
        sent = await gesture(b)
        add("제외한 앱에서는 열리지 않음", sent && log.isEmpty && pad.clicks == n + 1)
        model.preferences.excluded = []; model.configure()
    }

    private func toolChecks() async {
        model.dryRun = false
        let b = pad.global(pad.button)
        let sent = await gesture(b, moves: [spot(b, 2, 45), spot(b, 2, 72)])
        await wait(500)
        add("PDF 합치기 칸은 창을 띄움", sent && model.windows.isVisible("pdf.merge"))
        snap("pdf-empty", [model.windows["pdf.merge"]])
        model.windows.close("pdf.merge")

        let dir = FileManager.default.temporaryDirectory.appending(path: "ripple selftest \(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let files = [("계약서", 8), ("부록 1", 2), ("부록 2", 4)].map { name, pages in
            let url = dir.appending(path: "\(name).pdf")
            var box = CGRect(x: 0, y: 0, width: 595, height: 842)
            let ctx = CGContext(url as CFURL, mediaBox: &box, nil)!
            for p in 1...pages {
                ctx.beginPDFPage(nil)
                ctx.textPosition = CGPoint(x: 60, y: 740)
                CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "\(name) \(p)쪽", attributes: [.font: NSFont.boldSystemFont(ofSize: 54)])), ctx)
                ctx.setFillColor(gray: 0.85, alpha: 1)
                for l in 0..<14 { ctx.fill(CGRect(x: 60, y: 660 - l * 40, width: l % 4 == 3 ? 300 : 470, height: 14)) }
                ctx.endPDFPage()
            }
            ctx.closePDF()
            return url
        }
        model.pdf(.merge); await wait(400); window.orderOut(nil)
        if let w = model.windows["pdf.merge"], let job = model.job(.merge) {
            let sent = await drop(Array(files.prefix(2)), on: w, at(w, 160, 100))
            add("PDF 두 개를 끌어다 놓기", sent && job.files.map(\.pages).sorted() == [2, 8], "\(job.files.map(\.pages))쪽 \(job.problem ?? "")")
        }
        model.windows.close("pdf.merge")
        model.pdf(.merge, files: files); await wait(400); snap("pdf-merge", [model.windows["pdf.merge"]])
        window.orderOut(nil)
        if let w = model.windows["pdf.merge"], let job = model.job(.merge) {
            let sent = await drag(w, at(w, 90, 66), at(w, 90, 66 + 2 * 26 + 8))
            add("합칠 PDF를 끌어서 순서 바꾸기", sent && job.files.map(\.pages) == [2, 4, 8], "\(job.files.map(\.pages))쪽")
            snap("pdf-merge-after", [w])
        }
        model.windows.close("pdf.merge")
        model.pdf(.gather, files: [files[0]]); await wait(400); snap("pdf-gather", [model.windows["pdf.gather"]]); model.windows.close("pdf.gather")
        model.pdf(.images, files: [files[0]]); await wait(400); snap("pdf-images", [model.windows["pdf.images"]]); model.windows.close("pdf.images")
        // 도우미가 없으면 조용히 실패하고, 로그인 세션에 띄운 시험용 도우미와는 서로의 서명을 확인한 뒤 이야기합니다.
        let none = await model.keepAwake.tryLink(userAgent: false)
        add("도우미가 없어도 앱이 멀쩡함", none.version == nil || model.keepAwake.helper == .ready)
        if ProcessInfo.processInfo.environment["RIPPLE_USER_HELPER"] != nil {
            let link = await model.keepAwake.tryLink(userAgent: true)
            add("도우미와 통신", link.version == Bundle.main.infoDictionary?["CFBundleVersion"] as? String, "버전 \(link.version ?? "없음"), 켜기 요청 답: \(link.begin ?? "없음")")
            add("관리자 권한이 없으면 켜지 않음", link.begin != nil && link.begin != "켜짐" && !Power.sleepDisabled)
        }
        let job = PDFJob(.gather)
        job.add([files[0]])
        var made: URL?
        job.run { url, _, _ in made = url }
        for _ in 0..<40 where made == nil { await wait(50) }
        add("6분할 파일을 만듦", made.flatMap { PDFDocument(url: $0)?.pageCount } == 2)

        for page in SettingsPage.Page.allCases { model.showSettings(page); await wait(350); snap("settings-\(page.rawValue)", [model.windows["settings"]]) }
        add("제외할 앱의 처음 목록", model.preferences.excluded.isEmpty && !Preferences.usuallyExcluded.isEmpty && Preferences(store: .init(suiteName: "com.indextrown.Ripple.fresh")!).excluded == Preferences.usuallyExcluded)
        add("설정 창이 열림", model.windows.isVisible("settings"))
        await dragChecks()
        model.windows.close("settings")
        await menuChecks()
        model.showOnboarding(); await wait(350); snap("onboarding", [model.windows["onboarding"]]); model.windows.close("onboarding")
        model.windows.show("menu", "메뉴") { MenuPanel(model: model) }; await wait(350); snap("menu", [model.windows["menu"]]); model.windows.close("menu")
        model.hud.show("square.grid.3x2", "6분할했습니다", "2장으로 모았습니다"); await wait(250); snap("hud", [model.hud.window])
    }

    /// 창 안의 자리(왼쪽 위 원점)를 CGEvent 좌표로
    private func at(_ w: NSWindow, _ x: CGFloat, _ y: CGFloat) -> CGPoint {
        let o = Screens.flip(NSPoint(x: w.frame.minX, y: w.frame.maxY))
        return CGPoint(x: o.x + x, y: o.y + y)
    }
    private func onTop(_ w: NSWindow, _ p: CGPoint) -> Bool { NSWindow.windowNumber(at: Screens.flip(p), belowWindowWithWindowNumber: 0) == w.windowNumber }
    private func drag(_ w: NSWindow, _ a: CGPoint, _ b: CGPoint) async -> Bool {
        guard onTop(w, a), onTop(w, b) else { return false }
        return await move(a, b)
    }

    /// 파일을 다른 창에서 끌어와 `w`의 `b` 자리에 놓습니다.
    private func drop(_ files: [URL], on w: NSWindow, _ b: CGPoint) async -> Bool {
        let source = FileSource(frame: NSRect(x: 0, y: 0, width: 60, height: 60))
        source.files = files
        let tray = NSWindow(contentRect: source.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        tray.isReleasedWhenClosed = false
        tray.level = .floating
        tray.contentView = source
        tray.setFrameOrigin(NSPoint(x: w.frame.minX - 80, y: w.frame.midY))
        tray.orderFrontRegardless()
        defer { tray.close() }
        await wait(150)
        let a = Screens.flip(NSPoint(x: tray.frame.midX, y: tray.frame.midY))
        guard onTop(tray, a), onTop(w, b) else { return false }
        return await move(a, b)
    }

    private func move(_ a: CGPoint, _ b: CGPoint) async -> Bool {
        post(.mouseMoved, a); await wait(60); post(.leftMouseDown, a); await wait(60)
        for i in 1...14 { let t = CGFloat(i) / 14; post(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)); await wait(25) }
        await wait(250); post(.leftMouseUp, b); await wait(700)
        return true
    }

    private func dragChecks() async {
        window.orderOut(nil)
        model.showSettings(.slots); await wait(400)
        guard let w = model.windows["settings"] else { return }
        let before = model.slots.list
        let sent = await drag(w, at(w, 170, Self.firstRow), at(w, 170, Self.firstRow + 2 * Self.rowPitch))
        var want = before; want.insert(want.remove(at: 0), at: 2)
        add("칸을 끌어서 순서 바꾸기", sent && model.slots.list == want, model.slots.list.prefix(3).map(\.symbol).joined(separator: ", "))
        snap("after-drag", [w])
        model.slots.list = before
        let app = URL(filePath: "/System/Applications/Calculator.app")
        let dropped = await drop([app], on: w, at(w, 170, Self.firstRow + 4 * Self.rowPitch))
        add("Finder에서 앱을 끌어 칸에 넣기", dropped && model.slots.list[4] == .open(path: app.path(percentEncoded: false)), model.slots.list[4].name)
        model.slots.list = before
    }
    static let firstRow: CGFloat = 177, rowPitch: CGFloat = 44

    private func menuChecks() async {
        guard let icon = NSApp.windows.first(where: { $0.className.contains("StatusBar") }) else { return add("메뉴 막대 패널", false, "아이콘이 없음") }
        let p = Screens.flip(NSPoint(x: icon.frame.midX, y: icon.frame.midY))
        post(.mouseMoved, p); await wait(60); post(.leftMouseDown, p); await wait(60); post(.leftMouseUp, p); await wait(700)
        let panel = NSApp.windows.first { $0.isVisible && $0.className.contains("MenuBarExtra") }
        snap("menu-real", [panel])
        guard let panel else { return add("메뉴 막대 패널", false, "\(icon.frame) \(NSApp.windows.filter(\.isVisible).map(\.className))") }
        let item = at(panel, 90, panel.frame.height - 12 - 4 * 30 + 15)
        if onTop(panel, item) { post(.mouseMoved, item); await wait(60); post(.leftMouseDown, item); await wait(60); post(.leftMouseUp, item); await wait(700) }
        add("메뉴에서 칸 바꾸기를 누르면 패널이 닫히고 설정이 열림", model.windows.isVisible("settings") && model.settingsPage.now == .slots && !panel.isVisible)
        model.windows.close("settings")
    }

    private func finish(_ why: String?) {
        UserDefaults.ripple.removePersistentDomain(forName: "com.indextrown.Ripple.selftest")
        struct Out: Encodable { let stopped: String?; let checks: [Check] }
        if let data = try? JSONEncoder().encode(Out(stopped: why, checks: checks)) { print(String(decoding: data, as: UTF8.self)) }
        fflush(stdout)
        NSApp.terminate(nil)
    }
}
#endif
