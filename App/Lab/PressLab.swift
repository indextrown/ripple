import AppKit
import KkukCore

/// 진짜 버튼과 글 상자. 링을 쓴 뒤 이것들이 건드려지는지 봅니다.
@MainActor final class Pad: NSView {
    private(set) var clicks = 0
    var onClick: () -> Void = {}
    let button = NSButton(title: "이 버튼 위에서 꾹", target: nil, action: nil)
    let check = NSButton(checkboxWithTitle: "체크 상자", target: nil, action: nil)
    let text = NSTextView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        // 배경이 늘 밝으므로 안의 글과 버튼도 밝은 화면용으로 둡니다.
        appearance = NSAppearance(named: .aqua)
        button.target = self
        button.action = #selector(clicked)
        button.controlSize = .large
        text.string = "이 글 위에서도 꾹 눌러 보세요.\n링이 떠 있는 동안 글이 선택되면 안 됩니다.\n바로 끌면 평소처럼 선택되어야 합니다."
        text.font = .systemFont(ofSize: 14)
        text.isEditable = false
        text.drawsBackground = false
        [button, check, text].forEach(addSubview)
    }
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        button.frame = NSRect(x: 16, y: 20, width: 180, height: 36)
        check.frame = NSRect(x: 18, y: 74, width: 160, height: 24)
        text.frame = NSRect(x: 220, y: 18, width: max(0, bounds.width - 236), height: 84)
    }
    @objc private func clicked() { clicks += 1; onClick() }

    /// 뷰 안의 자리를 CGEvent 좌표로 바꿉니다.
    func global(_ view: NSView, _ dx: CGFloat = 0.5, _ dy: CGFloat = 0.5) -> CGPoint {
        let p = view.convert(NSPoint(x: view.bounds.width * dx, y: view.bounds.height * dy), to: nil)
        return Screens.flip(window?.convertPoint(toScreen: p) ?? .zero)
    }
}

@MainActor @Observable final class PressLab {
    struct Check: Codable, Sendable, Identifiable {
        var id: String { "\(delivery) \(name)" }
        let delivery: String
        let name: String
        let passed: Bool
        let detail: String
    }

    private(set) var trusted = AXIsProcessTrusted()
    private(set) var running = false
    private(set) var last = "아직 열지 않았습니다"
    /// 두 번째 링에 떠 있는 앱들. 비어 있으면 첫 번째 링입니다.
    @ObservationIgnored private(set) var apps: [NSRunningApplication] = []
    private(set) var clicks = 0
    private(set) var checks: [Check] = []
    private(set) var testing = false
    var delivery: Delivery = .holdBack { didSet { tap.machine.config.delivery = delivery } }

    let actions: Actions
    @ObservationIgnored let tap = PressTap()
    @ObservationIgnored let pad = Pad()
    @ObservationIgnored private var log: [PressMachine.Effect] = []

    init(lid: LidTest) {
        actions = Actions(lid: lid)
        tap.items = { [actions] in actions.ringItems }
        tap.machine.config.delivery = .holdBack
        pad.onClick = { [weak self] in self?.clicks += 1 }
        tap.onEffect = { [weak self] effect in
            guard let self else { return }
            self.log.append(effect)
            switch effect {
            case .open: self.apps = []; self.last = "링이 열렸습니다"
            case .stick: self.last = "링이 고정됐습니다. 칸을 누르거나 Esc로 닫으세요"
            case let .run(i): self.choose(i)
            case .cancel: self.apps = []; self.last = "닫았습니다"
            default: break
            }
        }
    }

    private func choose(_ i: Int) {
        if !apps.isEmpty {
            guard apps.indices.contains(i) else { return }
            let app = apps[i]
            apps = []
            last = "\(app.localizedName ?? "앱")으로 바꿨습니다"
            if !testing { NSApp.yieldActivation(to: app); app.activate() }
            return
        }
        let slot = actions.slots.list[i]
        last = "‘\(slot.name)’을 골랐습니다"
        // 마우스 이벤트를 처리하는 도중이므로, 실제 일은 끝난 다음에 시작합니다.
        Task {
            if slot == .switcher {
                apps = actions.runningApps()
                if apps.isEmpty { actions.hud.show("square.on.square", "켜져 있는 다른 앱이 없습니다"); return }
                tap.present(apps.enumerated().map { RingItem(id: $0.offset, name: $0.element.localizedName ?? "앱", icon: $0.element.icon) }, at: tap.center)
            } else if !testing { actions.run(slot, at: i) }
        }
    }

    func refresh() {
        trusted = AXIsProcessTrusted()
        if trusted, !running { running = tap.start() }
        if !trusted, running { tap.stop(); running = false }
    }

    func askPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    // MARK: 자동 시험

    private func post(_ type: CGEventType, _ p: CGPoint, count: Int64 = 1) {
        let e = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: count)
        e?.post(tap: .cghidEventTap)
    }
    private func wait(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    private func esc() {
        for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
    }

    /// 그 자리에서 맨 위에 있는 창이 우리 창일 때만 누릅니다. 다른 앱을 건드리지 않습니다.
    private func isOurs(_ p: CGPoint) -> Bool {
        NSWindow.windowNumber(at: Screens.flip(p), belowWindowWithWindowNumber: 0) == pad.window?.windowNumber
    }

    private func gesture(_ from: CGPoint, hold: Int, moves: [CGPoint] = []) async -> Bool {
        guard isOurs(from) else { return false }
        post(.mouseMoved, from); await wait(40)
        post(.leftMouseDown, from); await wait(hold)
        for m in moves { post(.leftMouseDragged, m); await wait(25) }
        post(.leftMouseUp, moves.last ?? from); await wait(120)
        return true
    }

    /// 칸 `i` 쪽으로 `r`만큼 떨어진 자리
    private func spot(_ p: CGPoint, _ i: Int, _ r: CGFloat) -> CGPoint {
        let a = Double(i) * .pi / 4 - .pi / 2
        return CGPoint(x: p.x + r * cos(a), y: p.y + r * sin(a))
    }

    /// 마우스를 몇 초 동안 직접 움직여, 두 방식 모두에서 아래 컨트롤이 어떻게 되는지 봅니다.
    func selfTest(_ modes: [Delivery] = [.holdBack], snapshot: (() async -> Void)? = nil) async {
        guard running, !testing else { return }
        testing = true
        checks = []
        let home = CGEvent(source: nil)?.location ?? .zero
        let chosen = delivery
        pad.window?.level = .floating
        pad.window?.orderFrontRegardless()
        NSApp.activate()
        await wait(400)
        for mode in modes {
            delivery = mode
            func add(_ name: String, _ ok: Bool, _ detail: String = "") {
                checks.append(Check(delivery: mode.rawValue, name: name, passed: ok, detail: detail))
            }
            let b = pad.global(pad.button), c = pad.global(pad.check, 0.2), t = pad.global(pad.text, 0.5, 0.45)
            func right(_ p: CGPoint, _ d: CGFloat) -> CGPoint { CGPoint(x: p.x + d, y: p.y) }
            func slots() -> [Int] { log.compactMap { if case let .run(i) = $0 { i } else { nil } } }
            func clear() { log = []; pad.text.setSelectedRange(NSRange(location: 0, length: 0)); pad.check.state = .off }

            clear(); var n = pad.clicks
            var sent = await gesture(b, hold: 60)
            add("보통 클릭은 그대로", sent && pad.clicks == n + 1, sent ? "눌림 \(pad.clicks - n)번" : "다른 창이 가려 누르지 않음")

            clear(); n = pad.clicks
            sent = await gesture(b, hold: 560, moves: [right(b, 20), right(b, 50), right(b, 72)])
            let cursor = CGEvent(source: nil)?.location ?? .zero
            add("버튼 위에서 밀어 고르기", sent && slots() == [2] && pad.clicks == n, "고른 칸 \(slots()), 버튼 눌림 \(pad.clicks - n)번")
            add("커서가 튀지 않음", sent && hypot(cursor.x - b.x - 72, cursor.y - b.y) < 3, "어긋남 \(Int(hypot(cursor.x - b.x - 72, cursor.y - b.y)))포인트")

            clear(); n = pad.clicks
            sent = await gesture(b, hold: 560)
            let stuck = log.contains(.stick)
            if let snapshot, mode == .holdBack { post(.mouseMoved, right(b, 72)); await wait(250); await snapshot() }
            esc(); await wait(120)
            add("제자리에서 놓으면 고정되고 Esc로 닫힘", sent && stuck && log.last == .cancel && pad.clicks == n, "버튼 눌림 \(pad.clicks - n)번")

            clear()
            sent = await gesture(b, hold: 560, moves: [right(b, 60), right(b, 12)])
            let pinned = log.last == .stick && !tap.machine.isIdle
            esc(); await wait(120)
            add("밀었다 가운데로 돌아와 놓아도 고정", sent && pinned && tap.machine.isIdle)

            clear()
            sent = await gesture(b, hold: 560)
            await wait(1200)
            let stays = !tap.machine.isIdle
            if sent, stays { post(.leftMouseDown, right(b, 72)); await wait(60); post(.leftMouseUp, right(b, 72)) }
            await wait(250)
            add("고정된 링에서 눌러 고르기", sent && stays && slots() == [2])

            if actions.slots.list[1] == .switcher, !actions.runningApps().isEmpty {
                clear()
                sent = await gesture(b, hold: 560, moves: [CGPoint(x: b.x + 40, y: b.y - 40), CGPoint(x: b.x + 51, y: b.y - 51)])
                await wait(350)
                let second = !apps.isEmpty && !tap.machine.isIdle
                if let snapshot { await snapshot() }
                esc(); await wait(150)
                add("앱 전환은 두 번째 링을 띄움", sent && second && tap.machine.isIdle, "앱 \(tap.ring.model.items.count)개")
            }

            clear()
            sent = await gesture(c, hold: 560, moves: [right(c, 30), right(c, 70)])
            add("체크 상자가 바뀌지 않음", sent && slots() == [2] && pad.check.state == .off)

            clear()
            sent = await gesture(t, hold: 560, moves: [right(t, 30), right(t, 70)])
            add("글이 선택되지 않음", sent && slots() == [2] && pad.text.selectedRange().length == 0, "선택된 글자 \(pad.text.selectedRange().length)개")

            clear()
            let word = pad.global(pad.text, 0.05, 0.1)
            sent = isOurs(word)
            if sent { for k in 1...2 { post(.leftMouseDown, word, count: Int64(k)); await wait(50); post(.leftMouseUp, word, count: Int64(k)); await wait(50) } }
            await wait(120)
            add("더블클릭은 낱말을 고름", sent && (1...6).contains(pad.text.selectedRange().length), "선택된 글자 \(pad.text.selectedRange().length)개")

            clear()
            await wait(600)
            sent = await gesture(pad.global(pad.text, 0.05, 0.1), hold: 40, moves: (1...5).map { right(pad.global(pad.text, 0.05, 0.1), CGFloat($0) * 16) })
            add("바로 끌면 평소처럼 선택", sent && log.allSatisfy { $0 == .startTimer || $0 == .cancelTimer } && pad.text.selectedRange().length > 0, "선택된 글자 \(pad.text.selectedRange().length)개")
        }
        // 여기부터는 칸의 실제 동작까지 이어 봅니다. 뜬 창은 바로 닫습니다.
        if modes == [.holdBack] {
            testing = false
            let b = pad.global(pad.button)
            if let i = actions.slots.list.firstIndex(of: .merge) {
                let sent = await gesture(b, hold: 560, moves: [spot(b, i, 45), spot(b, i, 72)])
                await wait(1300)
                let panel = NSApp.windows.compactMap { $0 as? NSOpenPanel }.first(where: \.isVisible)
                checks.append(Check(delivery: "holdBack", name: "PDF 합치기는 파일 고르는 창을 띄움", passed: sent && panel != nil, detail: ""))
                panel?.cancel(nil)
                await wait(400)
            }
            if let i = actions.slots.list.firstIndex(of: .edit) {
                let sent = await gesture(b, hold: 560, moves: [spot(b, i, 45), spot(b, i, 72)])
                await wait(600)
                let window = NSApp.windows.first { $0.title == "칸 바꾸기" && $0.isVisible }
                checks.append(Check(delivery: "holdBack", name: "칸 바꾸기는 창을 띄움", passed: sent && window != nil, detail: ""))
                if let window, let path = ProcessInfo.processInfo.environment["KKUK_SHOT"] { OwnWindows.save([window.windowNumber], to: path.replacingOccurrences(of: ".png", with: "-edit.png")) }
                window?.close()
            }
        }
        post(.mouseMoved, home)
        delivery = chosen
        pad.text.setSelectedRange(NSRange(location: 0, length: 0))
        pad.window?.level = .normal
        testing = false
    }
}
