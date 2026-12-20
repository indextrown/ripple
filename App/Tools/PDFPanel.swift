import PDFKit
import RippleCore
import SwiftUI
import UniformTypeIdentifiers

/// PDF 도구 하나의 상태. 파일을 받고, 고른 대로 새 파일을 만듭니다.
@MainActor @Observable final class PDFJob {
    enum Kind { case merge, gather, images
        var slot: Slot { switch self { case .merge: .merge; case .gather: .gather; case .images: .images } }
    }
    struct File: Identifiable, Equatable { let id = UUID(); let url: URL; let pages: Int }

    let kind: Kind
    var files: [File] = []
    var perSheet = 6
    var border = true
    var jpeg = false
    private(set) var working = false
    private(set) var problem: String?
    private(set) var previews: [NSImage] = []

    init(_ kind: Kind) { self.kind = kind }

    var ready: Bool { !working && files.count >= (kind == .merge ? 2 : 1) }
    var sheets: Int { ((files.first?.pages ?? 0) + perSheet - 1) / perSheet }

    func add(_ urls: [URL]) {
        problem = nil
        for url in urls {
            guard let doc = PDFDocument(url: url) else { problem = "‘\(url.lastPathComponent)’은 PDF가 아니거나 읽을 수 없습니다"; continue }
            guard !doc.isLocked else { problem = "‘\(url.lastPathComponent)’은 암호가 걸려 있습니다"; continue }
            let file = File(url: url, pages: doc.pageCount)
            if kind == .merge { files.append(file) } else { files = [file]; makePreviews(doc) }
        }
    }

    private func makePreviews(_ doc: PDFDocument) {
        guard kind == .gather else { return }
        previews = (0..<min(6, doc.pageCount)).compactMap { doc.page(at: $0)?.thumbnail(of: CGSize(width: 160, height: 160), for: .cropBox) }
    }

    /// 마우스를 읽는 일이 밀리지 않게 파일 작업은 뒤에서 합니다.
    func run(done: @escaping (URL, String, String) -> Void) {
        guard ready else { return }
        working = true
        problem = nil
        let urls = files.map(\.url), kind = kind, per = perSheet, border = border, jpeg = jpeg
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<(URL, String, String), Error> in
                Result {
                    switch kind {
                    case .merge: let r = try PDFTools.merge(urls); return (r.url, "PDF를 합쳤습니다", "\(urls.count)개, \(r.pages)쪽")
                    case .gather: let r = try PDFTools.gather(urls[0], per: per, border: border); return (r.url, "\(per)분할했습니다", "\(r.sheets)장으로 모았습니다")
                    case .images: let r = try PDFTools.images(urls[0], jpeg: jpeg); return (r.folder, "이미지로 저장했습니다", "\(r.count)장")
                    }
                }
            }.value
            working = false
            switch result {
            case let .success((url, title, detail)): done(url, title, detail)
            case let .failure(error): problem = error.localizedDescription
            }
        }
    }
}

struct PDFPanel: View {
    @Bindable var job: PDFJob
    let finish: (URL, String, String) -> Void
    @State private var choosing = false
    @State private var over = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if job.files.isEmpty { empty } else { filled }
            if let problem = job.problem { Label(problem, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
            if !job.files.isEmpty {
                Button { job.run(done: finish) } label: { Text(job.working ? "만드는 중" : action).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction).disabled(!job.ready)
            }
        }
        .padding(16)
        .frame(width: 320)
        .tint(Color.ripple)
        .background(over ? AnyShapeStyle(Color.ripple.opacity(0.12)) : AnyShapeStyle(.clear))
        .dropDestination(for: URL.self) { urls, _ in job.add(urls); return true } isTargeted: { over = $0 }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.pdf], allowsMultipleSelection: job.kind == .merge) { if case let .success(urls) = $0 { job.add(urls) } }
    }

    private var action: String {
        switch job.kind {
        case .merge: job.files.count < 2 ? "하나 더 넣어 주세요" : "합쳐서 저장"
        case .gather: "\(job.sheets)장으로 저장"
        case .images: "\(job.files.first?.pages ?? 0)장으로 저장"
        }
    }

    private var empty: some View {
        Button { choosing = true } label: {
            VStack(spacing: 8) {
                Image(systemName: job.kind.slot.symbol).font(.system(size: 28)).foregroundStyle(Color.ripple)
                Text(job.kind == .merge ? "합칠 PDF를 끌어다 놓으세요" : "PDF를 끌어다 놓으세요").font(.headline)
                Text("또는 눌러서 고르기").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).frame(height: 150)
            .background(.quaternary.opacity(0.4), in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private var filled: some View {
        switch job.kind {
        case .merge:
            List {
                ForEach(job.files) { file in
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary)
                        Text(file.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text("\(file.pages)쪽").foregroundStyle(.secondary).monospacedDigit()
                        Button("빼기", systemImage: "xmark.circle.fill") { job.files.removeAll { $0.id == file.id } }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.tertiary)
                    }
                }
                .onMove { job.files.move(fromOffsets: $0, toOffset: $1) }
            }
            .listStyle(.plain).scrollContentBackground(.hidden)
            .frame(height: min(260, CGFloat(job.files.count) * 27 + 12))
            HStack {
                Text("끌어서 순서를 바꾸세요. 모두 \(job.files.reduce(0) { $0 + $1.pages })쪽").font(.callout).foregroundStyle(.secondary)
                Spacer()
                Button("더 넣기") { choosing = true }
            }
        case .gather:
            fileName
            sheet
            Picker("한 장에", selection: $job.perSheet) { ForEach([2, 4, 6], id: \.self) { Text("\($0)분할").tag($0) } }.pickerStyle(.segmented).labelsHidden()
            Toggle("쪽마다 테두리", isOn: $job.border)
        case .images:
            fileName
            Picker("형식", selection: $job.jpeg) { Text("PNG, 글자가 또렷함").tag(false); Text("JPG, 파일이 작음").tag(true) }.pickerStyle(.radioGroup)
        }
    }

    private var fileName: some View {
        HStack {
            Text(job.files[0].url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button("바꾸기") { choosing = true }
        }
    }

    /// 저장할 첫 장을 실제 배치 그대로 보여 줍니다.
    private var sheet: some View {
        let size = job.previews.first?.size ?? CGSize(width: 595, height: 842)
        let layout = PDFTools.layout(for: size, per: job.perSheet)
        let scale = 150 / max(layout.sheet.width, layout.sheet.height)
        return Grid(horizontalSpacing: 3, verticalSpacing: 3) {
            ForEach(0..<layout.rows, id: \.self) { r in
                GridRow {
                    ForEach(0..<layout.columns, id: \.self) { c in
                        let i = r * layout.columns + c
                        ZStack {
                            if job.previews.indices.contains(i) {
                                Image(nsImage: job.previews[i]).resizable().scaledToFit().border(job.border ? Color.gray.opacity(0.6) : .clear, width: 0.5)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }
        }
        .padding(6)
        .frame(width: layout.sheet.width * scale, height: layout.sheet.height * scale)
        .background(.white, in: .rect(cornerRadius: 3))
        .shadow(color: .black.opacity(0.2), radius: 5, y: 2)
        .frame(maxWidth: .infinity)
        .accessibilityLabel("저장할 첫 장 미리 보기")
    }
}
