import AppKit
import KkukCore

/// 마우스를 읽어 링을 여닫습니다. 키보드는 링이 떠 있는 동안에만, Esc를 알아채려고 읽습니다.
@MainActor final class PressTap {
    /// 아래 앱의 버튼이 눌리지 않게 '뗌'을 보낼 화면 밖 자리.
    static let nowhere = CGPoint(x: -20_000, y: -20_000)

    var machine = PressMachine()
    var hold: Duration = .milliseconds(400)
    /// 링이 열릴 때마다 지금의 칸을 물어봅니다.
    var items: () -> [RingItem] = { [] }
    var onEffect: (PressMachine.Effect) -> Void = { _ in }
    private(set) var timeouts = 0
    /// 이벤트 하나를 처리하는 데 걸린 가장 긴 시간(초).
    private(set) var slowest = 0.0

    let ring = RingPanel()
    private var mouseTap: CFMachPort?
    private var ringTap: CFMachPort?
    private var heldDown: CGEvent?
    private var timer: Task<Void, Never>?

    var isRunning: Bool { mouseTap != nil }

    func start() -> Bool {
        guard mouseTap == nil else { return true }
        mouseTap = makeTap([.leftMouseDown, .leftMouseUp, .leftMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged])
        ringTap = makeTap([.keyDown, .mouseMoved])
        guard mouseTap != nil, ringTap != nil else { stop(); return false }
        setRingTap(false)
        return true
    }

    func stop() {
        timer?.cancel()
        for tap in [mouseTap, ringTap].compactMap({ $0 }) { CFMachPortInvalidate(tap) }
        mouseTap = nil
        ringTap = nil
        heldDown = nil
        machine.reset()
        ring.hide()
    }

    /// 칸을 고른 뒤 같은 자리에 이어서 띄우는 링.
    func present(_ items: [RingItem], at center: CGPoint) {
        guard machine.isIdle, !items.isEmpty else { return }
        machine.present(center: center, slots: items.count)
        self.center = center
        ring.show(items, at: center)
        setRingTap(true)
    }

    private func setRingTap(_ on: Bool) { if let ringTap { CGEvent.tapEnable(tap: ringTap, enable: on) } }

    private func makeTap(_ types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { proxy, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            nonisolated(unsafe) let (aProxy, anEvent, anInfo) = (proxy, event, info)
            // 탭을 메인 런루프에 붙였으므로 늘 메인 스레드에서 불립니다.
            let keep = MainActor.assumeIsolated {
                Unmanaged<PressTap>.fromOpaque(anInfo).takeUnretainedValue().receive(aProxy, type, anEvent)
            }
            return keep ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        // 버튼이나 글을 누르고 있는 동안에도 받으려면 common 모드여야 합니다.
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        return port
    }

    /// 이벤트를 그대로 흘려보낼지 돌려줍니다.
    private func receive(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent) -> Bool {
        let began = ContinuousClock.now
        defer { slowest = max(slowest, (ContinuousClock.now - began) / .seconds(1)) }
        // 링 전용 탭을 우리가 끌 때도 오는 알림이라 무시합니다.
        if type == .tapDisabledByUserInput { return true }
        if type == .tapDisabledByTimeout {
            timeouts += 1
            if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: true) }
            return true
        }
        let point = event.location
        let isMiddle = event.getIntegerValueField(.mouseEventButtonNumber) == 2
        let input: PressMachine.Input
        switch type {
        case .leftMouseDown, .otherMouseDown:
            if type == .otherMouseDown, !isMiddle { return true }
            let area = Screens.usable(at: point)
            if machine.isIdle { machine.config.slots = 8 }
            let plain = event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
            input = .down(point, center: RingGeometry.center(for: point, in: area ?? .infinite),
                          trigger: type == .leftMouseDown ? .left : .middle, eligible: area != nil && plain)
        case .leftMouseDragged: input = .dragged(point)
        case .leftMouseUp: input = .up(point)
        case .otherMouseDragged, .otherMouseUp:
            guard isMiddle else { return true }
            input = type == .otherMouseUp ? .up(point) : .dragged(point)
        case .mouseMoved:
            hover(point)
            return true
        case .keyDown:
            guard event.getIntegerValueField(.keyboardEventKeycode) == 53 else { return true }
            input = .escape
        default: return true
        }

        let output = machine.handle(input)
        if output.releaseHeldDown, let heldDown { heldDown.tapPostEvent(proxy) }
        if output.releaseHeldDown { heldDown = nil }
        if output.effects.contains(.startTimer), output.disposition == .swallow { heldDown = event.copy() }
        apply(output.effects)
        switch output.disposition {
        case .pass: return true
        case .swallow: return false
        case .neutralize:
            event.location = Self.nowhere
            return true
        }
    }

    /// 링이 남아 있을 때 가리킨 칸만 밝힙니다.
    private(set) var center = CGPoint.zero
    private func hover(_ point: CGPoint) {
        let slot = RingGeometry.hitSlot(center: center, point: point, count: machine.config.slots)
        if ring.model.aimed != slot { ring.model.aimed = slot }
    }

    private func apply(_ effects: [PressMachine.Effect]) {
        for effect in effects {
            switch effect {
            case .startTimer:
                timer?.cancel()
                timer = Task { [weak self, hold] in
                    try? await Task.sleep(for: hold)
                    guard !Task.isCancelled, let self else { return }
                    self.apply(self.machine.handle(.holdElapsed).effects)
                }
            case .cancelTimer: timer?.cancel()
            case let .open(_, center):
                heldDown = nil
                self.center = center
                ring.show(items(), at: center)
                setRingTap(true)
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
            case let .aim(slot):
                ring.model.aimed = slot
                if slot != nil { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
            case .stick: break
            case .run, .cancel:
                setRingTap(false)
                ring.hide()
            }
            onEffect(effect)
        }
    }
}
