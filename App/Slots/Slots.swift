import AppKit

/// 링의 한 칸이 하는 일.
enum Slot: Codable, Equatable, Hashable {
    case lid, switcher, merge, gather, images, edit, empty
    /// 앱이나 폴더
    case open(path: String)
    case link(name: String, url: String)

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
        case let .link(name, _): "\(name) 열기"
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
        case .link: "globe"
        }
    }

    /// 지정한 앱은 실제 아이콘으로, 폴더와 링크는 다른 도구와 같은 선 아이콘으로 보입니다.
    @MainActor var icon: NSImage? {
        if case let .open(path) = self, path.hasSuffix(".app") { NSWorkspace.shared.icon(forFile: path) } else { nil }
    }

    /// 사람이 적은 주소를 다듬습니다. 웹 주소가 아니면 nil입니다.
    static func link(from text: String) -> Slot? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: t.contains("://") ? t : "https://" + t), ["http", "https"].contains(url.scheme?.lowercased()), let host = url.host(), host.contains(".") else { return nil }
        return .link(name: host.replacingOccurrences(of: "www.", with: ""), url: url.absoluteString)
    }
}

@MainActor @Observable final class Slots {
    private static let key = "slots"
    var list: [Slot] { didSet { if let data = try? JSONEncoder().encode(list) { UserDefaults.standard.set(data, forKey: Self.key) } } }

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key), let saved = try? JSONDecoder().decode([Slot].self, from: data), saved.count == 8 {
            list = saved
        } else {
            list = Self.standard
        }
    }

    static var standard: [Slot] {
        // ChatGPT 앱은 받은 때에 따라 식별자가 달라서 이름으로도 찾습니다.
        let named = URL(filePath: "/Applications/ChatGPT.app")
        let chat = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.chat")
            ?? (FileManager.default.fileExists(atPath: named.path(percentEncoded: false)) ? named : nil)
        return [.lid, .switcher, .merge, .gather, .images, .open(path: URL.downloadsDirectory.path(percentEncoded: false)),
                chat.map { .open(path: $0.path(percentEncoded: false)) } ?? .empty, .edit]
    }
}
