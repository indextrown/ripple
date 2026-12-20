import SwiftUI

/// 여덟 칸을 바꾸는 화면. 줄을 끌어 순서를 바꾸고, 앱이나 폴더를 끌어다 넣습니다.
struct SlotEditor: View {
    let slots: Slots
    let pick: (Int) -> Void
    @State private var linking: Int?
    @State private var address = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("1번이 맨 위이고 시계 방향입니다. 줄을 끌어 순서를 바꾸고, Finder에서 앱이나 폴더를 줄 위로 끌어다 넣을 수도 있습니다.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(slots.list.indices, id: \.self) { row($0) }
            HStack { Spacer(); Button("처음 구성으로") { slots.list = Slots.standard } }
        }
        .alert("링크 넣기", isPresented: Binding(get: { linking != nil }, set: { if !$0 { linking = nil } })) {
            TextField("example.com", text: $address)
            Button("넣기") { if let i = linking, let link = Slot.link(from: address) { slots.list[i] = link }; address = "" }.disabled(Slot.link(from: address) == nil)
            Button("취소", role: .cancel) { address = "" }
        } message: { Text("자주 가는 주소를 적어 주세요.") }
    }

    private func row(_ i: Int) -> some View {
        let slot = slots.list[i]
        return HStack(spacing: 12) {
            Text("\(i + 1)").monospacedDigit().foregroundStyle(.secondary).frame(width: 14)
            Group {
                if let icon = slot.icon { Image(nsImage: icon).resizable() } else { Image(systemName: slot.symbol).font(.system(size: 16)) }
            }
            .frame(width: 26, height: 26)
            Text(slot.name).lineLimit(1)
            Spacer()
            Menu("바꾸기") {
                Button("앱이나 폴더 고르기…") { pick(i) }
                Button("링크 넣기…") { linking = i }
                Divider()
                ForEach(Slot.tools, id: \.symbol) { tool in Button(tool.name) { slots.list[i] = tool } }
            }
            .fixedSize()
        }
        .padding(.horizontal, 12).padding(.vertical, 5)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .draggable("slot:\(i)")
        .dropDestination(for: Dropped.self) { items, _ in
            switch items.first {
            case let .slot(from) where slots.list.indices.contains(from) && from != i:
                var list = slots.list
                list.insert(list.remove(at: from), at: i)
                slots.list = list
                return true
            case let .file(url):
                slots.list[i] = .open(path: url.path(percentEncoded: false))
                return true
            default: return false
            }
        }
    }

    private enum Dropped: Transferable {
        case slot(Int), file(URL), other
        static var transferRepresentation: some TransferRepresentation {
            ProxyRepresentation(importing: { (url: URL) in url.isFileURL ? .file(url) : .other })
            ProxyRepresentation(importing: { (text: String) in text.hasPrefix("slot:") ? Int(text.dropFirst(5)).map(Dropped.slot) ?? .other : .other })
        }
    }
}
