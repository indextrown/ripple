import Foundation

extension UserDefaults {
    /// 자동 시험은 따로 만든 저장소를 써서, 쓰던 설정을 건드리지 않습니다.
    @MainActor static let ripple: UserDefaults = {
        #if DEBUG
        let name = "com.indextrown.Ripple.selftest"
        if SelfTest.requested, let store = UserDefaults(suiteName: name) { store.removePersistentDomain(forName: name); return store }
        #endif
        return .standard
    }()
}

/// 사용자가 고르는 값. 모두 이 맥 안에만 저장합니다.
@MainActor @Observable final class Preferences {
    enum UpdateMode: String, CaseIterable, Identifiable {
        case silent, ask, manual
        var id: String { rawValue }
        var title: String { switch self { case .silent: "조용히 업데이트"; case .ask: "물어보고 업데이트"; case .manual: "직접 확인" } }
        var detail: String {
            switch self {
            case .silent: "내려받고, 맥을 쓰지 않을 때 저절로 바꿉니다"
            case .ask: "바뀐 점을 보여 주고 허락을 받습니다"
            case .manual: "내가 누를 때만 찾아봅니다"
            }
        }
    }
    enum Duration: Int, CaseIterable, Identifiable {
        case one = 3600, two = 7200, four = 14400, eight = 28800, unplugged = 0
        var id: Int { rawValue }
        var title: String { switch self { case .one: "1시간"; case .two: "2시간"; case .four: "4시간"; case .eight: "8시간"; case .unplugged: "전원 뺄 때까지" } }
    }

    @ObservationIgnored private let store: UserDefaults
    var left: Bool { didSet { store.set(left, forKey: "left") } }
    var middle: Bool { didSet { store.set(middle, forKey: "middle") } }
    var side: Bool { didSet { store.set(side, forKey: "side") } }
    var option: Bool { didSet { store.set(option, forKey: "option") } }
    var hold: Double { didSet { store.set(hold, forKey: "hold") } }
    var excluded: [String] { didSet { store.set(excluded, forKey: "excluded") } }
    var duration: Duration { didSet { store.set(duration.rawValue, forKey: "duration") } }
    var batteryFloor: Int { didSet { store.set(batteryFloor, forKey: "batteryFloor") } }
    var darkWhenClosed: Bool { didSet { store.set(darkWhenClosed, forKey: "darkWhenClosed") } }
    var updateMode: UpdateMode { didSet { store.set(updateMode.rawValue, forKey: "updateMode") } }
    var onboarded: Bool { didSet { store.set(onboarded, forKey: "onboarded") } }

    /// 왼쪽 버튼을 누른 채 쓰는 일이 많은 앱. 처음부터 빼 둡니다. 마지막 둘은 iPhone 미러링과 시뮬레이터입니다.
    static let usuallyExcluded = [
        "com.adobe.Photoshop", "com.adobe.illustrator", "com.adobe.PremierePro", "com.adobe.AfterEffects", "com.apple.FinalCut", "com.apple.logic10",
        "com.blackmagic-design.DaVinciResolve", "com.figma.Desktop", "com.bohemiancoding.sketch3", "org.blenderfoundation.blender", "com.valvesoftware.steam",
        "com.apple.ScreenContinuity", "com.apple.iphonesimulator",
    ]

    init(store: UserDefaults = .ripple) {
        self.store = store
        store.register(defaults: ["left": true, "hold": 0.4, "duration": 3600, "batteryFloor": 20, "darkWhenClosed": true, "excluded": Self.usuallyExcluded])
        left = store.bool(forKey: "left")
        middle = store.bool(forKey: "middle")
        side = store.bool(forKey: "side")
        option = store.bool(forKey: "option")
        hold = min(1, max(0.2, store.double(forKey: "hold")))
        excluded = store.stringArray(forKey: "excluded") ?? []
        duration = Duration(rawValue: store.integer(forKey: "duration")) ?? .one
        batteryFloor = min(80, max(10, store.integer(forKey: "batteryFloor")))
        darkWhenClosed = store.bool(forKey: "darkWhenClosed")
        updateMode = UpdateMode(rawValue: store.string(forKey: "updateMode") ?? "") ?? .ask
        onboarded = store.bool(forKey: "onboarded")
    }
}
