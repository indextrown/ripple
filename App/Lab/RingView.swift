import AppKit
import KkukCore
import SwiftUI

struct RingItem: Identifiable {
    let id: Int
    let name: String
    var symbol = "app"
    var icon: NSImage?
    /// 켜져 있는 기능은 주황색으로 보입니다.
    var on = false
}

@MainActor @Observable final class RingModel {
    var visible = false
    var aimed: Int?
    var items: [RingItem] = []
}

struct Annulus: Shape {
    func path(in rect: CGRect) -> Path {
        let band = (RingGeometry.diameter - RingGeometry.holeDiameter) / 2
        return Path(ellipseIn: rect.insetBy(dx: band / 2, dy: band / 2)).strokedPath(StrokeStyle(lineWidth: band))
    }
}

/// macOS 26 전에는 뒤를 흐리게 하는 재질로 유리를 대신합니다.
private struct BlurBehind: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// 확정한 값: 지름 200, 구멍 86, 투명도 50%, 강조 원 46, 아이콘 22, 이름표 13.
struct RingView: View {
    let model: RingModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var still

    private let orange = Color(red: 0.92, green: 0.36, blue: 0)
    private var radius: CGFloat { (RingGeometry.diameter + RingGeometry.holeDiameter) / 4 }
    private var paper: Color { scheme == .dark ? .black : .white }

    /// 왼쪽 위와 오른쪽 아래가 밝은 테두리.
    private var rim: LinearGradient {
        let bright = scheme == .dark ? 0.45 : 0.95
        return LinearGradient(colors: [.white.opacity(bright), .white.opacity(0.12), .white.opacity(bright * 0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 링의 칸 수가 바뀌는 순간에도 없는 칸을 가리키지 않게 합니다.
    private var aimed: Int? { model.aimed.flatMap { model.items.indices.contains($0) ? $0 : nil } }

    private func offset(_ i: Int) -> CGSize {
        let a = Double(i) / Double(model.items.count) * 2 * .pi - .pi / 2
        return CGSize(width: radius * cos(a), height: radius * sin(a))
    }

    var body: some View {
        VStack(spacing: 9) {
            ZStack {
                plate
                if let i = aimed {
                    Circle().fill(orange.gradient).frame(width: 46, height: 46).offset(offset(i))
                        .transition(.opacity)
                }
                ForEach(model.items) { item in
                    Group {
                        if let icon = item.icon {
                            Image(nsImage: icon).resizable().frame(width: 30, height: 30)
                        } else {
                            Image(systemName: item.symbol)
                                .font(.system(size: 19, weight: .medium))
                                .frame(width: 22, height: 22)
                                .foregroundStyle(aimed == item.id ? Color.white : item.on ? orange : Color.primary)
                        }
                    }
                    .overlay(alignment: .bottom) { if item.on { Circle().fill(aimed == item.id ? .white : orange).frame(width: 4, height: 4).offset(y: 8) } }
                    .offset(offset(item.id))
                }
            }
            .frame(width: RingGeometry.diameter, height: RingGeometry.diameter)
            label.frame(height: 28)
        }
        .scaleEffect(model.visible || still ? 1 : 0.9, anchor: UnitPoint(x: 0.5, y: 0.42))
        .opacity(model.visible ? 1 : 0)
        .animation(still ? nil : .spring(duration: model.visible ? 0.18 : 0.12), value: model.visible)
        .animation(still ? nil : .easeOut(duration: 0.16), value: model.aimed)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private var plate: some View {
        if opaque {
            Annulus().fill(paper).overlay(Annulus().stroke(.primary.opacity(0.35)))
        } else if #available(macOS 26, *) {
            // 추천값 50%: 유리 자체가 뒤를 흐리므로 색은 그 절반만 입힙니다.
            Color.clear
                .glassEffect(.regular.tint(paper.opacity(scheme == .dark ? 0.2 : 0.25)), in: Annulus())
                .overlay(Annulus().stroke(rim, lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 15, y: 12)
        } else {
            BlurBehind().clipShape(Annulus())
                .overlay(Annulus().fill(paper.opacity(0.5)))
                .overlay(Annulus().stroke(rim, lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 15, y: 12)
        }
    }

    @ViewBuilder private var label: some View {
        if let i = aimed {
            Text(model.items[i].name)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 28)
                .background(opaque ? AnyShapeStyle(paper) : AnyShapeStyle(.regularMaterial), in: .capsule)
                .overlay(Capsule().stroke(.white.opacity(0.5)))
        }
    }
}

/// 쓰던 앱의 입력을 뺏지 않고 모든 창 위에 뜨는 링 창.
@MainActor final class RingPanel {
    let model = RingModel()
    private let panel: NSPanel
    private let size = CGSize(width: 300, height: 320)
    private var hiding: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = NSHostingView(rootView: RingView(model: model))
    }

    var windowNumber: Int { panel.windowNumber }

    /// `center`는 왼쪽 위가 원점인 좌표입니다.
    func show(_ items: [RingItem], at center: CGPoint) {
        hiding?.cancel()
        model.items = items
        model.aimed = nil
        // 링 중심은 이름표(9 + 28)만큼 내용 가운데보다 위에 있습니다.
        let middle = CGPoint(x: center.x, y: center.y + (9 + 28) / 2)
        let cocoa = Screens.flip(middle)
        panel.setFrame(CGRect(x: cocoa.x - size.width / 2, y: cocoa.y - size.height / 2, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        model.visible = true
    }

    func hide() {
        // 고른 칸이 잠깐 보이고 나서 사라지게 합니다.
        let pause = model.aimed == nil ? 0 : 110
        hiding = Task { [panel, model] in
            try? await Task.sleep(for: .milliseconds(pause))
            if Task.isCancelled { return }
            model.visible = false
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { panel.orderOut(nil) }
        }
    }
}

/// CGEvent(왼쪽 위 원점)와 AppKit(왼쪽 아래 원점) 좌표를 바꿉니다.
@MainActor enum Screens {
    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }
    static func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: primaryHeight - p.y) }

    /// 메뉴 막대와 Dock을 뺀 영역. 그 밖에서는 링을 열지 않습니다.
    static func usable(at point: CGPoint) -> CGRect? {
        let p = flip(point)
        return NSScreen.screens.first { $0.visibleFrame.contains(p) }.map {
            let f = $0.visibleFrame
            return CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        }
    }
}
