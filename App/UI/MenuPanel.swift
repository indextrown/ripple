import RippleCore
import SwiftUI

/// 메뉴 막대에서 여는 패널. 덮개 켜두기가 켜져 있는지, 언제 꺼지는지를 먼저 보여 줍니다.
struct MenuPanel: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        @Bindable var p = model.preferences
        VStack(alignment: .leading, spacing: 10) {
            if !model.trusted {
                VStack(alignment: .leading, spacing: 8) {
                    Text("링을 열려면 허락이 필요합니다").font(.headline)
                    Button("손쉬운 사용 허락하기") { model.askAccessibility(); dismiss() }.buttonStyle(.borderedProminent)
                }
                .card()
            }
            VStack(alignment: .leading, spacing: 10) {
                Toggle(isOn: Binding(get: { model.keepAwake.isAwake }, set: { _ in model.keepAwake.toggle() })) {
                    Label("덮개 닫아도 켜두기", systemImage: "laptopcomputer").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch).disabled(model.keepAwake.isStarting)
                Picker("시간", selection: $p.duration) { ForEach(Preferences.Duration.allCases) { Text($0.title).tag($0) } }
                    .pickerStyle(.menu)
                    .onChange(of: p.duration) { model.keepAwake.applyPreferences() }
            }
            .card()
            if model.keepAwake.isOn {
                VStack(spacing: 8) {
                    line("clock", "남은 시간", model.keepAwake.remaining.map { Words.time(Double($0)) } ?? "전원 뺄 때까지")
                    line("battery.50percent", "배터리", "\(model.keepAwake.battery.map { "\($0)%" } ?? "없음"), \(p.batteryFloor)%에서 끔")
                    line("thermometer.medium", "맥 온도", model.keepAwake.hot ? "뜨거움" : "정상")
                }
                .card()
            } else if model.keepAwake.leftOn {
                Text("시간이나 배터리와 상관없이 계속 켜져 있습니다. 스위치를 끄면 다시 잠듭니다.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).card()
            }
            if let last = model.keepAwake.last {
                VStack(alignment: .leading, spacing: 3) {
                    Text(last.title)
                    if !last.detail.isEmpty { Text(last.detail).foregroundStyle(.secondary) }
                    Text(last.at, format: .dateTime.month().day().hour().minute()).foregroundStyle(.secondary)
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true).card()
            }
            VStack(spacing: 2) {
                item("칸 바꾸기", "slider.horizontal.3") { model.showSettings(.slots) }
                item("설정", "gearshape") { model.showSettings() }
                item("업데이트 확인", "arrow.down.circle") { model.updater.check() }
                item("Ripple 끝내기", "power") { NSApp.terminate(nil) }
            }
        }
        .padding(12)
        .frame(width: 300)
        .tint(Color.ripple)
    }

    private func line(_ symbol: String, _ name: String, _ value: String) -> some View {
        HStack { Image(systemName: symbol).frame(width: 20); Text(name); Spacer(); Text(value).foregroundStyle(.secondary).monospacedDigit() }
    }

    private func item(_ name: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button { dismiss(); action() } label: {
            HStack { Image(systemName: symbol).frame(width: 20); Text(name); Spacer() }.padding(.vertical, 5).padding(.horizontal, 8).contentShape(.rect)
        }
        .buttonStyle(HoverRow())
    }
}

private struct HoverRow: ButtonStyle {
    @State private var over = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(over || configuration.isPressed ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 7))
            .onHover { over = $0 }
    }
}

extension View {
    func card() -> some View { padding(12).frame(maxWidth: .infinity, alignment: .leading).background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12)) }
}
