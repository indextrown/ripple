import SwiftUI

/// 첫 실행. 허락을 왜 받는지 한 줄씩 적고, 마지막에 링을 직접 열어 보게 합니다.
struct OnboardingView: View {
    let model: AppModel
    @State private var step = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Group {
                switch step {
                case 0: permissions
                case 1: updates
                default: tryIt
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            HStack {
                if step > 0 { Button("이전") { step -= 1 } }
                Spacer()
                Button(step == 2 ? "시작하기" : "계속") { next() }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
                    .disabled(step == 0 && !model.trusted)
            }
        }
        .padding(26)
        .frame(width: 460, height: 400)
        .tint(Color.ripple)
    }

    private func next() {
        if step < 2 { step += 1; return }
        model.preferences.onboarded = true
        model.windows.close("onboarding")
        model.hud.show("cursorarrow.click.2", "준비됐습니다", "어디서든 꾹 눌러 보세요")
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("시작하기 전에").font(.title.bold())
            HStack(spacing: 12) {
                Image(systemName: "accessibility").font(.title3).frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text("손쉬운 사용").bold()
                    Text("다른 앱 위에서 꾹 누르는 것을 알아챕니다. 꼭 필요합니다.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if model.trusted { Image(systemName: "checkmark").foregroundStyle(Color.ripple).bold().accessibilityLabel("허락함") }
                else { Button("허락하기") { model.askAccessibility() } }
            }
            .card()
            HelperRow(model: model).card()
            Text("도우미는 덮개를 닫아도 켜 둘 때만 필요합니다. 나중에 허락해도 됩니다.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var updates: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("새 버전이 나오면").font(.title.bold())
            UpdateChoice(model: model)
            Text("설정에서 언제든 바꿀 수 있습니다.").font(.callout).foregroundStyle(.secondary)
        }
    }

    private var tryIt: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(model.ringOpened ? "잘하셨어요" : "여기를 꾹 눌러 보세요").font(.title.bold())
            Text("링이 열리면 손을 떼세요. 그대로 고정되고, 칸을 누르면 실행됩니다. 누른 채 칸까지 밀었다 놓아도 됩니다. 닫을 때는 Esc를 누르거나 링 밖을 누릅니다.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            RoundedRectangle(cornerRadius: 14)
                .fill(LinearGradient(colors: [Color(red: 0.36, green: 0.72, blue: 0.93), Color(red: 0.80, green: 0.91, blue: 0.97), Color(red: 1, green: 0.70, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay { if model.ringOpened { Image(systemName: "checkmark").font(.largeTitle.bold()).foregroundStyle(.white) } }
        }
    }
}
