import AppKit
import SwiftUI

/// 링의 한 칸이 하는 일.
enum Slot: Codable, Equatable {
    case lid, switcher, merge, gather, images, edit, empty
    /// 앱이나 폴더
    case open(path: String)

    static let tools: [Slot] = [.lid, .switcher, .merge, .gather, .images, .edit]

    @MainActor var name: String {
        switch self {
        case .lid: "덮개 켜두기"
        case .switcher: "앱 전환"
        case .merge: "PDF 합치기"
        case .gather: "PDF 6분할"
        case .images: "PDF를 이미지로"
        case .edit: "칸 바꾸기"
        case .empty: "앱 지정하기"
        case let .open(path): "\(FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: "")) 열기"
        }
    }

    var symbol: String {
        switch self {
        case .lid: "laptopcomputer"
        case .switcher: "square.on.square"
        case .merge: "doc.badge.plus"
        case .gather: "square.grid.3x2"
        case .images: "photo"
        case .edit: "slider.horizontal.3"
        case .empty: "plus"
        case .open: "folder"
        }
    }

    /// 지정한 앱은 실제 아이콘으로, 폴더는 다른 도구와 같은 선 아이콘으로 보입니다.
    @MainActor var icon: NSImage? {
        if case let .open(path) = self, path.hasSuffix(".app") { NSWorkspace.shared.icon(forFile: path) } else { nil }
    }
}

@MainActor @Observable final class Slots {
    private static let key = "slots"
    var list: [Slot] { didSet { if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: Self.key) } } }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Slot].self, from: data), saved.count == 8 {
            list = saved
        } else {
            // ChatGPT 앱은 받은 때에 따라 식별자가 달라서 이름으로도 찾습니다.
            let named = URL(filePath: "/Applications/ChatGPT.app")
            let chat = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.chat")
                ?? (FileManager.default.fileExists(atPath: named.path(percentEncoded: false)) ? named : nil)
            list = [.lid, .switcher, .merge, .gather, .images, .open(path: URL.downloadsDirectory.path(percentEncoded: false)),
                    chat.map { .open(path: $0.path(percentEncoded: false)) } ?? .empty, .edit]
        }
    }
}

/// 여덟 칸을 바꾸는 창.
struct SlotEditor: View {
    let slots: Slots
    let pick: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("칸 바꾸기").font(.title2.bold())
            Text("맨 위가 1번이고 시계 방향입니다. 앱이나 폴더를 줄 위로 끌어다 놓아도 됩니다.").foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(slots.list.indices, id: \.self) { i in
                HStack(spacing: 12) {
                    Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 16)
                    Group {
                        if let icon = slots.list[i].icon { Image(nsImage: icon).resizable() } else { Image(systemName: slots.list[i].symbol).font(.system(size: 17)) }
                    }
                    .frame(width: 26, height: 26)
                    Text(slots.list[i].name)
                    Spacer()
                    Menu("바꾸기") {
                        Button("앱이나 폴더 고르기…") { pick(i) }
                        Divider()
                        ForEach(Slot.tools, id: \.symbol) { tool in Button(tool.name) { slots.list[i] = tool } }
                    }
                    .fixedSize()
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 10))
                .dropDestination(for: URL.self) { urls, _ in
                    guard let url = urls.first(where: \.isFileURL) else { return false }
                    slots.list[i] = .open(path: url.path(percentEncoded: false))
                    return true
                }
            }
        }
        .padding(22).frame(width: 440)
    }
}
