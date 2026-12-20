import SwiftUI

extension Color { static let ripple = Color(red: 0.92, green: 0.36, blue: 0) }

/// 이름마다 창을 하나만 두고, 다시 부르면 앞으로 가져옵니다.
@MainActor final class Windows {
    private var open: [String: NSWindow] = [:]

    @discardableResult func show(_ id: String, _ title: String, near point: NSPoint? = nil, floating: Bool = false, fresh: Bool = false, @ViewBuilder _ content: () -> some View) -> NSWindow {
        if fresh { open[id]?.close(); open[id] = nil }
        let window = open[id] ?? {
            let host = NSHostingController(rootView: content())
            host.sizingOptions = [.preferredContentSize]
            let w = NSWindow(contentViewController: host)
            w.title = title
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.level = floating ? .floating : .normal
            w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            host.view.layoutSubtreeIfNeeded()
            if let point, let area = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame {
                let s = w.frame.size
                w.setFrameTopLeftPoint(NSPoint(x: min(max(point.x - s.width / 2, area.minX + 8), area.maxX - s.width - 8), y: max(min(point.y + s.height / 2, area.maxY - 8), area.minY + s.height + 8)))
            } else { w.center() }
            open[id] = w
            return w
        }()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        return window
    }

    func close(_ id: String) { open[id]?.close() }
    func isVisible(_ id: String) -> Bool { open[id]?.isVisible ?? false }
    subscript(id: String) -> NSWindow? { open[id] }
}
