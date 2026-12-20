import KkukCore
import SwiftUI

private struct PadView: NSViewRepresentable {
    let pad: Pad
    func makeNSView(context: Context) -> Pad { pad }
    func updateNSView(_ view: Pad, context: Context) {}
}

struct LabView: View {
    let press: PressLab
    let lid: LidTest
    private let orange = Color(red: 0.92, green: 0.36, blue: 0)

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            pressSection
            Divider()
            lidSection
        }
        .padding(24)
        .frame(width: 620)
        .tint(orange)
        .task {
            while !Task.isCancelled {
                press.refresh()
                if !lid.isRunning { lid.refresh() }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // MARK: 1. 꾹 누르기

    @ViewBuilder private var pressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. 꾹 눌러 링 열기").font(.title2.bold())
            if press.running {
                Text("0.4초 누르면 링이 열립니다. 그대로 떼면 고정되고, 칸을 누르면 실행됩니다. 누른 채 칸까지 밀었다 놓아도 됩니다. 다른 앱 위에서도 열립니다.").fixedSize(horizontal: false, vertical: true)
                PadView(pad: press.pad).frame(height: 118)
                    .background(LinearGradient(colors: [Color(red: 0.36, green: 0.72, blue: 0.93), Color(red: 0.80, green: 0.91, blue: 0.97), Color(red: 1, green: 0.70, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing), in: .rect(cornerRadius: 12))
                HStack {
                    Text(press.last).foregroundStyle(.secondary)
                    Spacer()
                    Text("버튼 눌림 \(press.clicks)번").monospacedDigit()
                }
                HStack(spacing: 12) {
                    Button(press.testing ? "시험하는 중" : "자동 시험") { Task { await press.selfTest() } }.disabled(press.testing)
                    Text("몇 초 동안 마우스가 저절로 움직입니다.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("칸 바꾸기") { press.actions.edit() }
                }
                if !press.checks.isEmpty, !press.testing { results }
            } else {
                Text("다른 앱 위에서 누른 마우스를 알아채려면 ‘손쉬운 사용’ 허락이 필요합니다. 허락하면 이 화면이 저절로 바뀝니다.")
                Button("손쉬운 사용 허락하기") { press.askPermission() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var results: some View {
        let failed = press.checks.filter { !$0.passed }
        return VStack(alignment: .leading, spacing: 4) {
            Text(failed.isEmpty ? "\(press.checks.count)가지 모두 통과했습니다" : "\(press.checks.count)가지 가운데 \(failed.count)가지가 실패했습니다").bold()
            ForEach(failed) { Text("\($0.name): \($0.detail)") }
        }
    }

    // MARK: 2. 덮개

    @ViewBuilder private var lidSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2. 덮개 닫아도 켜두기").font(.title2.bold())
            switch lid.phase {
            case .asking:
                Text("macOS가 띄운 창에 관리자 암호를 넣어 주세요. 이 앱은 암호를 보지 못합니다.")
            case .keeping:
                Text("덮개를 닫아도 켜져 있습니다. 1시간이 지나거나 배터리가 20%가 되면 저절로 꺼집니다.").bold()
                Button("끄기") { lid.stop() }
            case .waiting:
                Text("이제 덮개를 닫으세요. \(Int(lid.needed))초가 지나면 소리가 납니다. 소리가 나면 여세요.").bold()
                Button("그만두기") { lid.stop() }
            case .closed:
                Text("덮개가 닫혀 있습니다. \(Int(lid.closedSoFar))초째")
            case let .finished(r):
                verdict(r)
                startButtons
            case let .stopped(why):
                Text(why)
                startButtons
            case .idle:
                Text("시험하는 동안만 잠자기를 막습니다. 시간이 지나거나 배터리가 20%가 되거나 이 앱이 꺼지면 저절로 되돌립니다. 가방에 넣지 말고 책상 위에서 해 주세요.")
                startButtons
            }
            if lid.sleepDisabled, !lid.isRunning {
                HStack {
                    Text("지금 이 맥은 잠자기가 막혀 있습니다.").foregroundStyle(orange).bold()
                    Button("되돌리기") { lid.restoreNow() }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var startButtons: some View {
        HStack(spacing: 10) {
            Button("1분 시험") { lid.start(seconds: 60) }.buttonStyle(.borderedProminent)
            Button("10분 시험") { lid.start(seconds: 600) }
        }
        .disabled(lid.isRunning || lid.sleepDisabled)
    }

    private func verdict(_ r: LidReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(sentence(r)).bold()
            if let used = r.batteryUsed { Text("배터리 \(used)% 사용, 기록이 가장 길게 빈 시간 \(Int(r.longestGap.rounded()))초").foregroundStyle(.secondary) }
        }
    }

    private func sentence(_ r: LidReport) -> String {
        switch r.verdict {
        case .passed: "통과했습니다. 덮개를 닫은 \(Int(r.lidClosed))초 동안 잠들지 않았습니다."
        case .slept: "실패했습니다. \(Int(r.asleep))초 동안 잠들었습니다."
        case .tooShort: "덮개를 \(Int(r.lidClosed))초만 닫아서 판단하기에 짧습니다."
        case .lidNeverClosed: "덮개를 닫은 기록이 없습니다."
        }
    }
}
