import CoreGraphics
import Testing
@testable import RippleCore

private let p = CGPoint(x: 500, y: 400)
private func down(_ point: CGPoint = p, _ trigger: Trigger = .hold, eligible: Bool = true) -> PressMachine.Input {
    .down(point, center: point, trigger: trigger, eligible: eligible)
}

@Suite struct PressMachineTests {
    @Test func quickClickReachesTheApp() {
        var m = PressMachine()
        let first = m.handle(down())
        let last = m.handle(.up(p))
        #expect(first.disposition == .swallow)
        #expect(last.disposition == .pass)
        // 누름은 정확히 한 번만 전달됩니다.
        #expect(last.releaseHeldDown)
        #expect(last.effects == [.cancelTimer])
        #expect(m.isIdle)
    }

    @Test func earlyDragNeverOpensTheRing() {
        var m = PressMachine()
        _ = m.handle(down())
        let small = m.handle(.dragged(CGPoint(x: p.x + 3, y: p.y)))
        #expect(small.effects.isEmpty && !small.releaseHeldDown)
        let drag = m.handle(.dragged(CGPoint(x: p.x + 9, y: p.y)))
        #expect(drag.disposition == .pass && drag.effects == [.cancelTimer])
        #expect(drag.releaseHeldDown)
        // 늦게 온 타이머는 무시합니다.
        #expect(m.handle(.holdElapsed).effects.isEmpty)
        let next = m.handle(.dragged(CGPoint(x: p.x + 60, y: p.y)))
        #expect(next.disposition == .pass && !next.releaseHeldDown)
        #expect(m.handle(.up(p)).disposition == .pass)
        #expect(m.isIdle)
    }

    @Test func holdAimReleaseRuns() {
        var m = PressMachine()
        _ = m.handle(down())
        #expect(m.handle(.holdElapsed).effects == [.open(origin: p, center: p)])
        #expect(m.handle(.dragged(CGPoint(x: p.x + 80, y: p.y))).effects == [.aim(2)])
        #expect(m.handle(.dragged(CGPoint(x: p.x + 90, y: p.y))).effects.isEmpty)
        let up = m.handle(.up(CGPoint(x: p.x + 90, y: p.y)))
        #expect(up.disposition == .swallow && up.effects == [.run(2)])
        #expect(m.isIdle)
    }

    @Test func heldBackPressNeverReachesTheAppOnceTheRingOpens() {
        var m = PressMachine()
        var outputs = [m.handle(down()), m.handle(.holdElapsed)]
        outputs.append(m.handle(.dragged(CGPoint(x: p.x, y: p.y - 70))))
        outputs.append(m.handle(.up(p)))
        #expect(outputs.allSatisfy { $0.disposition == .swallow && !$0.releaseHeldDown })
        #expect(outputs.last?.effects == [.run(0)])
    }

    @Test func releasingBackInTheCenterKeepsTheRing() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed)
        _ = m.handle(.dragged(CGPoint(x: p.x, y: p.y + 70)))
        #expect(m.handle(.dragged(p)).effects == [.aim(nil)])
        #expect(m.handle(.up(p)).effects == [.stick])
        #expect(m.isRingVisible)
    }

    @Test func aSecondRingIsPickedByClicking() {
        var m = PressMachine()
        m.present(center: p, slots: 4)
        #expect(m.isRingVisible)
        _ = m.handle(down(CGPoint(x: p.x, y: p.y + 70)))
        #expect(m.handle(.up(CGPoint(x: p.x, y: p.y + 70))).effects == [.run(2)])
    }

    @Test func releasingInPlaceKeepsTheRingAndThenAClickPicks() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed)
        #expect(m.handle(.up(p)).effects == [.stick])
        #expect(m.isRingVisible)
        #expect(m.handle(down(CGPoint(x: p.x - 72, y: p.y))).disposition == .swallow)
        let up = m.handle(.up(CGPoint(x: p.x - 72, y: p.y)))
        #expect(up.disposition == .swallow && up.effects == [.run(6)])
    }

    @Test func clickingOutsideAStickyRingClosesIt() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed); _ = m.handle(.up(p))
        #expect(m.handle(down(CGPoint(x: p.x + 300, y: p.y))).disposition == .swallow)
        #expect(m.handle(.up(p)).effects == [.cancel])
        #expect(m.isIdle)
    }

    @Test func escapeWhilePressedKeepsTheUpFromTheApp() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed)
        #expect(m.handle(.escape) == .init(.swallow, [.cancel]))
        #expect(m.handle(.dragged(CGPoint(x: 0, y: 0))).disposition == .swallow)
        #expect(m.handle(.up(p)) == .init(.swallow))
        #expect(m.isIdle)
    }

    /// 파일을 누르고 머뭇거리다 끌어 옮기는 때. 엉뚱한 칸이 실행되면 안 됩니다.
    @Test(arguments: [Trigger.hold, .instant]) func releasingFarAwayRunsNothing(trigger: Trigger) {
        var m = PressMachine()
        _ = m.handle(down(p, trigger)); _ = m.handle(.holdElapsed)
        #expect(m.handle(.dragged(CGPoint(x: p.x + 90, y: p.y))).effects == [.aim(2)])
        #expect(m.handle(.dragged(CGPoint(x: p.x + 900, y: p.y))).effects == [.aim(nil)])
        #expect(m.handle(.up(CGPoint(x: p.x + 900, y: p.y))) == .init(.swallow, [.cancel]))
        #expect(m.isIdle)
    }

    @Test func aLongFlickStillPicksAndComingBackAimsAgain() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed)
        _ = m.handle(.dragged(CGPoint(x: p.x + 900, y: p.y)))
        #expect(m.handle(.dragged(CGPoint(x: p.x + 240, y: p.y))).effects == [.aim(2)])
        #expect(m.handle(.up(CGPoint(x: p.x + 240, y: p.y))).effects == [.run(2)])
    }

    /// 화면 구석에서는 링이 안쪽으로 밀려 열립니다. 그때도 보이는 칸은 모두 고를 수 있어야 합니다.
    @Test func everyVisibleSlotIsInReachFromACorner() {
        let screen = CGRect(x: 0, y: 38, width: 1512, height: 900)
        for corner in [CGPoint(x: 0, y: 38), CGPoint(x: 1511, y: 38), CGPoint(x: 0, y: 937), CGPoint(x: 1511, y: 937)] {
            let c = RingGeometry.center(for: corner, in: screen)
            for i in 0..<8 {
                let a = Double(i) * .pi / 4
                #expect(!RingGeometry.isFar(CGPoint(x: c.x + 100 * cos(a), y: c.y + 100 * sin(a)), origin: corner, center: c))
            }
        }
    }

    @Test func escapePassesWhenNoRingIsOpen() {
        var m = PressMachine()
        #expect(m.handle(.escape).disposition == .pass)
        _ = m.handle(down())
        #expect(m.handle(.escape).disposition == .pass)
    }

    @Test func excludedPlacesAreLeftAlone() {
        var m = PressMachine()
        #expect(m.handle(down(eligible: false)) == .init(.pass))
        #expect(m.handle(.holdElapsed).effects.isEmpty)
        #expect(m.handle(.up(p)) == .init(.pass))
    }

    @Test func instantTriggerOpensAtOnceAndIsNeverForwarded() {
        var m = PressMachine()
        #expect(m.handle(down(p, .instant)) == .init(.swallow, [.open(origin: p, center: p)]))
        #expect(m.handle(.up(p)) == .init(.swallow, [.stick]))
    }

    @Test func aLostUpDoesNotWedgeTheMachine() {
        var m = PressMachine()
        _ = m.handle(down()); _ = m.handle(.holdElapsed)
        let again = m.handle(down())
        #expect(again.disposition == .swallow)
        #expect(again.effects == [.cancelTimer, .cancel, .startTimer])
        #expect(m.handle(.up(p)).disposition == .pass)
        #expect(m.isIdle)
    }
}

@Suite struct RingGeometryTests {
    @Test func slotsGoClockwiseFromTheTop() {
        let around = (0..<8).map { i -> Int? in
            let a = Double(i) * .pi / 4 - .pi / 2
            return RingGeometry.slot(from: p, to: CGPoint(x: p.x + 70 * cos(a), y: p.y + 70 * sin(a)), count: 8)
        }
        #expect(around == Array(0..<8))
        #expect(RingGeometry.slot(from: p, to: CGPoint(x: p.x + 10, y: p.y), count: 8) == nil)
    }

    @Test func ringStaysOnScreenIncludingItsLabel() {
        let screen = CGRect(x: -1512, y: 38, width: 1512, height: 900)
        for point in [CGPoint(x: -1512, y: 38), CGPoint(x: -1, y: 937), CGPoint(x: -700, y: 500)] {
            let c = RingGeometry.center(for: point, in: screen)
            let box = CGRect(x: c.x - 100, y: c.y - 100, width: 200, height: 200 + RingGeometry.labelRoom)
            #expect(screen.contains(box))
        }
        #expect(RingGeometry.center(for: CGPoint(x: -700, y: 500), in: screen) == CGPoint(x: -700, y: 500))
    }
}
