import AppKit
import RippleCore
import os

/// 마우스를 읽어 링을 여닫습니다. 전용 스레드에서 돌아, 앱이 바빠도 마우스가 밀리지 않습니다.
/// 키보드는 링이 떠 있는 동안에만, Esc를 알아채려고 읽습니다.
final class PressEngine: @unchecked Sendable {
    struct Config: Sendable, Equatable {
        var left = true, middle = false, side = false, option = false
        var hold = 0.4
        /// 지금 앞에 있는 앱이 제외 목록에 있으면 왼쪽 버튼에 끼어들지 않습니다.
        var excluded = false
        /// 메뉴 막대와 Dock을 뺀 화면들. 왼쪽 위가 원점입니다.
        var screens: [CGRect] = []
        var slots = 8
    }

    private let shared = OSAllocatedUnfairLock(initialState: Config())
    private let handler: @MainActor @Sendable (PressMachine.Effect) -> Void

    // 아래는 모두 전용 스레드에서만 만집니다.
    private var machine = PressMachine()
    private var center = CGPoint.zero
    private var hovered: Int?
    private var heldDown: CGEvent?
    private var timer: CFRunLoopTimer?
    private var optionTimer: CFRunLoopTimer?
    private var optionOpen = false
    private var mouseTap: CFMachPort?
    private var ringTap: CFMachPort?
    private var loop: CFRunLoop?

    init(handler: @escaping @MainActor @Sendable (PressMachine.Effect) -> Void) { self.handler = handler }

    func update(_ change: @Sendable (inout Config) -> Void) { shared.withLock(change) }
    var config: Config { shared.withLock { $0 } }

    @MainActor func start() -> Bool {
        guard loop == nil else { return true }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [self] in
            mouseTap = makeTap([.leftMouseDown, .leftMouseUp, .leftMouseDragged, .otherMouseDown, .otherMouseUp, .otherMouseDragged, .flagsChanged])
            ringTap = makeTap([.keyDown, .mouseMoved])
            guard mouseTap != nil, ringTap != nil else { ready.signal(); return }
            setRingTap(false)
            loop = CFRunLoopGetCurrent()
            ready.signal()
            CFRunLoopRun()
            for tap in [mouseTap, ringTap].compactMap({ $0 }) { CFMachPortInvalidate(tap) }
        }
        thread.name = "Ripple mouse"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return loop != nil
    }

    @MainActor func stop() {
        guard let loop else { return }
        self.loop = nil
        CFRunLoopStop(loop)
        CFRunLoopWakeUp(loop)
    }

    /// 칸을 고른 뒤 같은 자리에 이어서 띄우는 링. 열리면 `.open`이 옵니다.
    func present(slots: Int) {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { @Sendable [self] in
            guard machine.isIdle else { return }
            machine.present(center: center, slots: slots)
            hovered = nil
            setRingTap(true)
            emit(.open(origin: center, center: center))
        }
        CFRunLoopWakeUp(loop)
    }

    /// 떠 있는 링을 아무것도 고르지 않고 닫습니다. 고정해 둔 채 화면이 잠겼을 때 씁니다.
    func close() {
        guard let loop else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { @Sendable [self] in if machine.isRingVisible { _ = escape(nil, nil) } }
        CFRunLoopWakeUp(loop)
    }

    private func emit(_ effect: PressMachine.Effect) {
        DispatchQueue.main.async { [handler] in MainActor.assumeIsolated { handler(effect) } }
    }

    private func setRingTap(_ on: Bool) { if let ringTap { CGEvent.tapEnable(tap: ringTap, enable: on) } }

    private func makeTap(_ types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { proxy, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let keep = Unmanaged<PressEngine>.fromOpaque(info).takeUnretainedValue().receive(proxy, type, event)
            return keep ? Unmanaged.passUnretained(event) : nil
        }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback,
                                           userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return nil }
        CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, port, 0), .commonModes)
        return port
    }

    private func after(_ seconds: Double, _ job: @escaping () -> Void) -> CFRunLoopTimer? {
        let t = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + seconds, 0, 0, 0) { _ in job() }
        CFRunLoopAddTimer(CFRunLoopGetCurrent(), t, .commonModes)
        return t
    }

    /// 이벤트를 그대로 흘려보낼지 돌려줍니다.
    private func receive(_ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent) -> Bool {
        // 링 전용 탭을 우리가 끌 때도 오는 알림이라 무시합니다.
        if type == .tapDisabledByUserInput { return true }
        if type == .tapDisabledByTimeout {
            if let mouseTap { CGEvent.tapEnable(tap: mouseTap, enable: true) }
            if machine.isRingVisible { setRingTap(true) }
            return true
        }
        let config = self.config, point = event.location
        switch type {
        case .leftMouseDown:
            if optionOpen {
                // Option으로 연 링에서 칸을 누르면 고정된 링처럼 다룹니다.
                optionOpen = false
                machine.present(center: center, slots: config.slots)
            }
            let plain = event.flags.isDisjoint(with: [.maskCommand, .maskControl, .maskAlternate, .maskShift])
            return handle(down(point, .hold, plain && config.left && !config.excluded, config), event, proxy)
        case .leftMouseDragged: return handle(.dragged(point), event, proxy)
        case .leftMouseUp: return handle(.up(point), event, proxy)
        case .otherMouseDown, .otherMouseDragged, .otherMouseUp:
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            guard button == 2 ? config.middle : (3...4).contains(button) && config.side else { return true }
            switch type {
            case .otherMouseDown: return handle(down(point, .instant, true, config), event, proxy)
            case .otherMouseUp: return handle(.up(point), event, proxy)
            default: return handle(.dragged(point), event, proxy)
            }
        case .flagsChanged:
            optionChanged(event.flags, point, config)
            return true
        case .mouseMoved:
            if optionOpen { _ = handle(.dragged(point), event, proxy) } else { hover(point) }
            return true
        case .keyDown:
            return event.getIntegerValueField(.keyboardEventKeycode) == 53 ? escape(event, proxy) : true
        default: return true
        }
    }

    private func escape(_ event: CGEvent?, _ proxy: CGEventTapProxy?) -> Bool {
        let pass = handle(.escape, event, proxy)
        // Option으로 연 링에는 마우스의 ‘뗌’이 오지 않습니다. 기다리면 다음에 열리지 않습니다.
        if optionOpen { optionOpen = false; machine.reset() }
        return pass
    }

    private func down(_ point: CGPoint, _ trigger: Trigger, _ allowed: Bool, _ config: Config) -> PressMachine.Input {
        if machine.isIdle { machine.config.slots = config.slots }
        let area = config.screens.first { $0.contains(point) }
        // 잠금 화면에서는 링이 보이지 않는 채 칸이 실행될 수 있어 끼어들지 않습니다.
        return .down(point, center: RingGeometry.center(for: point, in: area ?? .infinite), trigger: trigger, eligible: allowed && area != nil && !Power.screenLocked)
    }

    private func optionChanged(_ flags: CGEventFlags, _ point: CGPoint, _ config: Config) {
        if let optionTimer { CFRunLoopTimerInvalidate(optionTimer) }
        optionTimer = nil
        let held = flags.intersection([.maskCommand, .maskControl, .maskAlternate, .maskShift])
        if config.option, held == .maskAlternate, machine.isIdle {
            optionTimer = after(config.hold) { [self] in
                // 그사이 글자를 쳤으면 Option 조합을 쓰는 중이므로 열지 않습니다.
                guard machine.isIdle, CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > config.hold,
                      let here = CGEvent(source: nil)?.location else { return }
                optionOpen = true
                _ = handle(down(here, .instant, true, config), nil, nil)
                if machine.isIdle || !machine.isRingVisible { optionOpen = false; machine.reset() }
            }
        } else if optionOpen, !held.contains(.maskAlternate) {
            optionOpen = false
            _ = handle(.up(CGEvent(source: nil)?.location ?? point), nil, nil)
        }
    }

    /// 링이 고정돼 있을 때 가리킨 칸만 밝힙니다.
    private func hover(_ point: CGPoint) {
        let slot = RingGeometry.hitSlot(center: center, point: point, count: machine.config.slots)
        if hovered != slot { hovered = slot; emit(.aim(slot)) }
    }

    private func handle(_ input: PressMachine.Input, _ event: CGEvent?, _ proxy: CGEventTapProxy?) -> Bool {
        let output = machine.handle(input)
        if output.releaseHeldDown { if let proxy { heldDown?.tapPostEvent(proxy) }; heldDown = nil }
        for effect in output.effects {
            switch effect {
            case .startTimer:
                heldDown = event?.copy()
                if let timer { CFRunLoopTimerInvalidate(timer) }
                timer = after(config.hold) { [self] in if !Power.screenLocked { _ = handle(.holdElapsed, nil, nil) } }
            case .cancelTimer:
                if let timer { CFRunLoopTimerInvalidate(timer) }
                timer = nil
            case let .open(_, center):
                heldDown = nil
                hovered = nil
                self.center = center
                setRingTap(true)
                emit(effect)
            case .aim, .stick: emit(effect)
            case .run, .cancel:
                setRingTap(false)
                emit(effect)
            }
        }
        return output.disposition == .pass
    }
}
