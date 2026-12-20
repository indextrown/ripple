import AppKit
import PDFKit
import Testing
@testable import RippleCore

@Suite struct PDFToolsTests {
    let dir: URL
    init() throws {
        dir = FileManager.default.temporaryDirectory.appending(path: "ripple pdf \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private func make(_ name: String, _ pages: [String], size: CGSize = CGSize(width: 595, height: 842), password: String? = nil) -> URL {
        let url = dir.appending(path: name)
        var box = CGRect(origin: .zero, size: size)
        let info = password.map { [kCGPDFContextUserPassword: $0, kCGPDFContextOwnerPassword: $0] as CFDictionary }
        let ctx = CGContext(url as CFURL, mediaBox: &box, info)!
        for text in pages {
            ctx.beginPDFPage(nil)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 60)]))
            ctx.textPosition = CGPoint(x: 80, y: size.height / 2)
            CTLineDraw(line, ctx)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return url
    }
    private func text(_ url: URL, _ page: Int) -> String { PDFDocument(url: url)?.page(at: page)?.string ?? "" }

    @Test func mergesInOrderAndKeepsTheOriginals() throws {
        let a = make("a.pdf", ["A1", "A2"]), b = make("b.pdf", ["B1"])
        let before = try Data(contentsOf: a)
        let r = try PDFTools.merge([b, a])
        #expect(r.pages == 3)
        #expect((0..<3).map { text(r.url, $0).trimmingCharacters(in: .whitespacesAndNewlines) } == ["B1", "A1", "A2"])
        #expect(try Data(contentsOf: a) == before)
        #expect(try PDFTools.merge([a, b]).url.lastPathComponent == "합친 PDF 2.pdf")
    }

    @Test func gathersSixPerSheetWithSearchableText() throws {
        let f = make("강의.pdf", (1...8).map { "P\($0)" })
        let r = try PDFTools.gather(f, per: 6)
        #expect(r.sheets == 2 && r.url.lastPathComponent == "강의 6분할.pdf")
        #expect(PDFDocument(url: r.url)?.pageCount == 2)
        #expect((1...6).allSatisfy { text(r.url, 0).contains("P\($0)") } && !text(r.url, 0).contains("P7"))
        #expect(text(r.url, 1).contains("P7") && text(r.url, 1).contains("P8"))
        // 첫 쪽은 왼쪽 위, 여섯째 쪽은 오른쪽 아래에 있어야 합니다.
        let page = try #require(PDFDocument(url: r.url)?.page(at: 0))
        let s = try #require(page.string as NSString?)
        let p1 = try #require(page.selection(for: s.range(of: "P1"))).bounds(for: page), p6 = try #require(page.selection(for: s.range(of: "P6"))).bounds(for: page)
        #expect(p1.midX < p6.midX && p1.midY > p6.midY)
    }

    @Test func layoutFollowsThePageShape() {
        let tall = PDFTools.layout(for: CGSize(width: 595, height: 842), per: 6), wide = PDFTools.layout(for: CGSize(width: 1280, height: 720), per: 6)
        #expect(tall.columns == 3 && tall.rows == 2 && tall.sheet.width > tall.sheet.height)
        #expect(wide.columns == 2 && wide.rows == 3 && wide.sheet.width > wide.sheet.height)
    }

    @Test func savesOneImagePerPage() throws {
        let f = make("표.pdf", (1...10).map(String.init), size: CGSize(width: 360, height: 180))
        let r = try PDFTools.images(f, dpi: 144)
        let names = try FileManager.default.contentsOfDirectory(atPath: r.folder.path(percentEncoded: false)).sorted()
        #expect(r.count == 10 && names.count == 10 && names.first?.precomposedStringWithCanonicalMapping == "표 01쪽.png")
        let rep = try #require(NSImageRep(contentsOf: r.folder.appending(path: names[0])))
        #expect(rep.pixelsWide == 720 && rep.pixelsHigh == 360)
        let j = try PDFTools.images(f, dpi: 72, jpeg: true)
        #expect(j.folder.lastPathComponent == "표 이미지 2")
        #expect(try FileManager.default.contentsOfDirectory(atPath: j.folder.path(percentEncoded: false)).allSatisfy { $0.hasSuffix(".jpg") })
    }

    @Test func explainsLockedAndBrokenFiles() throws {
        let locked = make("비밀.pdf", ["X"], password: "1234")
        #expect(throws: PDFTools.Failure.locked("비밀.pdf")) { try PDFTools.gather(locked, per: 6) }
        #expect(throws: PDFTools.Failure.locked("비밀.pdf")) { try PDFTools.merge([locked]) }
        let broken = dir.appending(path: "깨짐.pdf")
        try Data("no".utf8).write(to: broken)
        #expect(throws: PDFTools.Failure.unreadable("깨짐.pdf")) { try PDFTools.images(broken) }
    }
}
