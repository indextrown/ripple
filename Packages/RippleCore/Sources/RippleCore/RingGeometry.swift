import CoreGraphics

/// 링의 치수와 방향 계산. 좌표는 CGEvent와 같이 왼쪽 위가 원점이고 y가 아래로 커집니다.
public enum RingGeometry {
    public static let diameter: CGFloat = 200
    public static let holeDiameter: CGFloat = 86
    /// 누른 채 밀 때, 이만큼 움직여야 칸을 고른 것으로 봅니다. 눈에 보이는 구멍 크기와 거의 같습니다.
    public static let deadZone: CGFloat = 38
    /// 누른 채 링에서 이보다 멀어지면 고르지 않습니다. 파일을 끌어 옮기던 중일 수 있습니다.
    public static let reach: CGFloat = 250
    /// 링 아래 이름표가 들어갈 자리.
    public static let labelRoom: CGFloat = 44

    /// 맨 위가 0번이고 시계 방향으로 늘어납니다. 가운데에 있으면 nil입니다.
    public static func slot(from origin: CGPoint, to point: CGPoint, count: Int, deadZone: CGFloat = deadZone) -> Int? {
        let dx = point.x - origin.x, dy = point.y - origin.y
        guard count > 0, hypot(dx, dy) >= deadZone else { return nil }
        let step = 2 * CGFloat.pi / CGFloat(count)
        let index = Int(((atan2(dy, dx) + .pi / 2) / step).rounded())
        return ((index % count) + count) % count
    }

    /// 누른 자리와 링 가운데에서 모두 멀리 벗어났는지. 화면 구석에서는 링이 누른 자리에서 떨어져 열립니다.
    public static func isFar(_ point: CGPoint, origin: CGPoint, center: CGPoint) -> Bool {
        [origin, center].allSatisfy { hypot(point.x - $0.x, point.y - $0.y) > reach }
    }

    /// 링이 남아 있을 때 누른 자리의 칸. 링 밖이나 가운데 구멍이면 nil입니다.
    public static func hitSlot(center: CGPoint, point: CGPoint, count: Int) -> Int? {
        guard hypot(point.x - center.x, point.y - center.y) <= diameter / 2 + 8 else { return nil }
        return slot(from: center, to: point, count: count, deadZone: holeDiameter / 2)
    }

    /// 링과 이름표가 화면 밖으로 나가지 않게 가운데를 옮깁니다.
    public static func center(for point: CGPoint, in screen: CGRect, margin: CGFloat = 6) -> CGPoint {
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            low > high ? (low + high) / 2 : min(max(value, low), high)
        }
        let r = diameter / 2 + margin
        return CGPoint(x: clamp(point.x, screen.minX + r, screen.maxX - r),
                       y: clamp(point.y, screen.minY + r, screen.maxY - r - labelRoom))
    }
}
