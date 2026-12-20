import AppKit
import SwiftUI

/// 화면 위 가운데에 잠깐 떴다 사라지는 알림.
@MainActor final class HUD {
    private let panel: NSPanel
    private var hiding: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
    }

    private(set) var last = ""

    func show(_ symbol: String, _ title: String, _ detail: String = "", seconds: Double = 2.4) {
        last = title
        hiding?.cancel()
        let host = NSHostingView(rootView: Capsule(symbol: symbol, title: title, detail: detail))
        panel.contentView = host
        let size = host.fittingSize
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let f = screen.visibleFrame
        panel.setFrame(CGRect(x: f.midX - size.width / 2, y: f.maxY - size.height + 8, width: size.width, height: size.height), display: true)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: "\(title) \(detail)", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        hiding = Task { [panel] in
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }

    private struct Capsule: View {
        let symbol: String, title: String, detail: String
        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Color(red: 0.92, green: 0.36, blue: 0).gradient, in: .circle)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(.secondary) }
                }
            }
            .padding(.leading, 8).padding(.trailing, 18).padding(.vertical, 8)
            .background(.regularMaterial, in: .capsule)
            .overlay(SwiftUI.Capsule().stroke(.white.opacity(0.4)))
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
            .padding(24)
            .fixedSize()
        }
    }
}
