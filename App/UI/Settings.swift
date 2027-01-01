import ServiceManagement
import SwiftUI

@MainActor @Observable final class SettingsPage {
    enum Page: String, CaseIterable, Identifiable {
        case general, slots, lid, updates, about
        var id: String { rawValue }
        var title: String { switch self { case .general: "열기"; case .slots: "칸"; case .lid: "덮개"; case .updates: "업데이트"; case .about: "정보" } }
        var symbol: String { switch self { case .general: "cursorarrow.click.2"; case .slots: "circle.grid.cross"; case .lid: "laptopcomputer"; case .updates: "arrow.down.circle"; case .about: "info.circle" } }
    }
    var now = Page.general
}

struct SettingsView: View {
    let model: AppModel
    let page: SettingsPage

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) { ForEach(SettingsPage.Page.allCases, content: tab) }.padding(.vertical, 8)
            Divider()
            ScrollView { content(page.now).padding(22).frame(maxWidth: .infinity, alignment: .leading) }
        }
        .frame(width: 520, height: 560)
        .tint(Color.ripple)
    }

    private func tab(_ p: SettingsPage.Page) -> some View {
        let on = page.now == p
        return Button { page.now = p } label: {
            VStack(spacing: 3) {
                Image(systemName: p.symbol).font(.system(size: 17)).frame(height: 21)
                Text(p.title).font(.caption)
            }
            .frame(width: 74, height: 48)
            .foregroundStyle(on ? AnyShapeStyle(Color.ripple) : AnyShapeStyle(.secondary))
            .background(on ? AnyShapeStyle(.quaternary.opacity(0.7)) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 10))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private func content(_ p: SettingsPage.Page) -> some View {
        switch p {
        case .general: GeneralPage(model: model)
        case .slots: SlotEditor(slots: model.slots, pick: model.pick)
        case .lid: LidPage(model: model)
        case .updates: UpdatePage(model: model)
        case .about: AboutPage(model: model)
        }
    }
}

private struct GeneralPage: View {
    let model: AppModel
    @State private var atLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        @Bindable var p = model.preferences
        VStack(alignment: .leading, spacing: 18) {
            if !model.trusted {
                HStack { Text("링을 열려면 ‘손쉬운 사용’ 허락이 필요합니다."); Spacer(); Button("허락하기") { model.askAccessibility() } }.card()
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("무엇으로 열까요").font(.headline)
                Toggle("왼쪽 버튼을 꾹 누르기", isOn: $p.left)
                Toggle("휠 버튼 누르기", isOn: $p.middle)
                Toggle("마우스 옆 버튼 누르기", isOn: $p.side)
                Toggle("Option 키를 꾹 누르기", isOn: $p.option)
                if p.middle || p.side { Text("켠 버튼은 링이 가져가므로, 다른 앱에서는 원래 하던 일을 하지 않습니다.").font(.callout).foregroundStyle(.secondary) }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack { Text("누르는 시간").font(.headline); Spacer(); Text("\(p.hold, format: .number.precision(.fractionLength(1)))초").monospacedDigit() }
                Slider(value: $p.hold, in: 0.2...1, step: 0.1)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("왼쪽 버튼으로 열지 않을 앱").font(.headline)
                Text("그림, 영상, 게임처럼 버튼을 누른 채 쓰는 앱입니다. 휠 버튼과 Option은 그대로 쓸 수 있습니다.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                ForEach(p.excluded, id: \.self) { id in excludedRow(id) }
                Button("앱 더하기…", action: add)
            }
            Divider()
            Toggle("맥을 켤 때 Ripple도 켜기", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in
                    do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { atLogin = SMAppService.mainApp.status == .enabled }
                }
        }
        .onChange(of: [p.left, p.middle, p.side, p.option]) { model.configure() }
        .onChange(of: p.hold) { model.configure() }
        .onChange(of: p.excluded) { model.configure() }
    }

    /// 깔려 있는 앱만 보여 줍니다. 깔려 있지 않은 앱은 목록에 남아 있어도 해가 없습니다.
    @ViewBuilder private func excludedRow(_ id: String) -> some View {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))).resizable().frame(width: 22, height: 22)
                Text(FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacingOccurrences(of: ".app", with: ""))
                Spacer()
                Button("빼기") { model.preferences.excluded.removeAll { $0 == id } }
            }
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.prompt = "더하기"
        panel.begin { r in
            guard r == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier, !model.preferences.excluded.contains(id) else { return }
            model.preferences.excluded.append(id)
        }
    }
}

private struct LidPage: View {
    let model: AppModel
    var body: some View {
        @Bindable var p = model.preferences
        VStack(alignment: .leading, spacing: 18) {
            Text("외부 모니터 없이 덮개를 닫아도 작업이 이어집니다. 켜 둔 동안에는 가방에 넣지 마세요.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HelperRow(model: model).card()
            VStack(alignment: .leading, spacing: 8) {
                Text("언제 끌까요").font(.headline)
                Picker("시간", selection: $p.duration) { ForEach(Preferences.Duration.allCases) { Text($0.title).tag($0) } }.pickerStyle(.menu).fixedSize()
                HStack { Text("배터리가 이만큼 남으면"); Slider(value: Binding(get: { Double(p.batteryFloor) }, set: { p.batteryFloor = Int($0) }), in: 10...80, step: 5); Text("\(p.batteryFloor)%").monospacedDigit().frame(width: 40, alignment: .trailing) }
                Text("맥이 뜨거워지거나 Ripple이 꺼지면 언제나 저절로 끕니다. 덮개를 닫은 채 꺼지면 맥이 잠듭니다.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 6) {
                Toggle("덮개를 닫으면 화면 끄기", isOn: $p.darkWhenClosed)
                Text("닫은 채 화면이 다시 켜지면, 아무도 쓰지 않을 때 다시 끕니다. 외부 모니터나 원격 제어를 쓰는 동안에는 끄지 않습니다.").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text("화면이 꺼질 때 잠글지는 맥의 잠금 화면 설정을 따릅니다.").font(.callout).foregroundStyle(.secondary)
                    Button("설정 열기") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")!) }.buttonStyle(.link)
                }
            }
        }
        .onChange(of: p.duration) { model.keepAwake.applyPreferences() }
        .onChange(of: p.batteryFloor) { model.keepAwake.applyPreferences() }
    }
}

struct HelperRow: View {
    let model: AppModel
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "key").font(.title3).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text("Ripple 도우미").bold()
                Text(model.keepAwake.helper == .needsApproval ? "시스템 설정에서 ‘백그라운드에서 허용’을 켜 주세요" : "맥의 잠자기 설정만 바꾸는 관리자 프로그램입니다").font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if model.keepAwake.helper == .ready { Image(systemName: "checkmark").foregroundStyle(Color.ripple).bold().accessibilityLabel("허락함") }
            else { Button("허락하기") { model.keepAwake.installHelper() } }
        }
    }
}

struct UpdateChoice: View {
    let model: AppModel
    var body: some View {
        @Bindable var p = model.preferences
        Picker("업데이트 방식", selection: $p.updateMode) {
            ForEach(Preferences.UpdateMode.allCases) { m in
                VStack(alignment: .leading, spacing: 1) { Text(m.title).bold(); Text(m.detail).font(.callout).foregroundStyle(.secondary) }.padding(.vertical, 4).tag(m)
            }
        }
        .pickerStyle(.radioGroup).labelsHidden()
        .onChange(of: p.updateMode) { model.updater.apply() }
    }
}

private struct UpdatePage: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            UpdateChoice(model: model)
            Text("덮개 켜두기를 쓰거나 PDF를 만드는 중이면 끝날 때까지 기다립니다.").foregroundStyle(.secondary)
            HStack {
                Button("지금 확인") { model.updater.check() }
                if let d = model.updater.lastCheck { Text("마지막 확인 \(d, format: .relative(presentation: .named))").foregroundStyle(.secondary) }
            }
        }
        .onAppear { model.updater.adoptChoice() }
    }
}

private struct AboutPage: View {
    let model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                VStack(alignment: .leading) {
                    Text("Ripple").font(.title.bold())
                    Text("버전 \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")").foregroundStyle(.secondary)
                }
            }
            Text("파일은 이 맥에서만 처리하고 밖으로 보내지 않습니다. 인터넷은 새 버전을 확인할 때만 씁니다.").fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("홈페이지") { NSWorkspace.shared.open(URL(string: "https://github.com/indextrown/ripple")!) }
                Button("처음 안내 다시 보기") { model.showOnboarding() }
                Button("함께 쓴 오픈소스") { if let url = Bundle.main.url(forResource: "Licenses", withExtension: "txt") { NSWorkspace.shared.open(url) } }
            }
            Divider()
            Button("Ripple 지우기…", role: .destructive) { model.uninstall() }
            Text("도우미와 바꾼 설정까지 모두 되돌리고 지웁니다.").font(.callout).foregroundStyle(.secondary)
        }
    }
}
