import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// 원본은 건드리지 않고 늘 새 파일을 만듭니다.
public enum PDFTools {
    public enum Failure: LocalizedError, Equatable {
        case unreadable(String), locked(String), cannotWrite(String)
        public var errorDescription: String? {
            switch self {
            case let .unreadable(name): "‘\(name)’을 읽지 못했습니다"
            case let .locked(name): "‘\(name)’은 암호가 걸려 있습니다"
            case let .cannotWrite(name): "‘\(name)’을 저장하지 못했습니다"
            }
        }
    }

    /// 순서대로 이어 붙입니다. 새 파일과 쪽수를 돌려줍니다.
    public static func merge(_ files: [URL]) throws -> (url: URL, pages: Int) {
        let out = PDFDocument()
        for file in files {
            guard let doc = PDFDocument(url: file) else { throw Failure.unreadable(file.lastPathComponent) }
            guard !doc.isLocked else { throw Failure.locked(file.lastPathComponent) }
            for i in 0..<doc.pageCount {
                guard let page = doc.page(at: i)?.copy() as? PDFPage else { throw Failure.unreadable(file.lastPathComponent) }
                out.insert(page, at: out.pageCount)
            }
        }
        guard let first = files.first else { throw Failure.unreadable("PDF") }
        let url = free(first.deletingLastPathComponent(), "합친 PDF", "pdf")
        guard out.write(to: url) else { throw Failure.cannotWrite(url.lastPathComponent) }
        return (url, out.pageCount)
    }

    public struct Layout: Equatable, Sendable { public let sheet: CGSize; public let columns: Int; public let rows: Int }

    /// A4를 세로나 가로로 놓아 보고, 쪽이 가장 크게 들어가는 배치를 고릅니다.
    public static func layout(for page: CGSize, per count: Int, margin: CGFloat = 24, gap: CGFloat = 10) -> Layout {
        let a4 = CGSize(width: 595.28, height: 841.89)
        var best = Layout(sheet: a4, columns: 1, rows: count), top: CGFloat = 0
        for sheet in [a4, CGSize(width: a4.height, height: a4.width)] {
            for columns in 1...max(1, count) where count % columns == 0 {
                let l = Layout(sheet: sheet, columns: columns, rows: count / columns)
                let c = cell(l, 0, margin, gap)
                let scale = min(c.width / page.width, c.height / page.height)
                if scale > top { (best, top) = (l, scale) }
            }
        }
        return best
    }

    private static func cell(_ l: Layout, _ i: Int, _ margin: CGFloat, _ gap: CGFloat) -> CGRect {
        let w = (l.sheet.width - 2 * margin - gap * CGFloat(l.columns - 1)) / CGFloat(l.columns)
        let h = (l.sheet.height - 2 * margin - gap * CGFloat(l.rows - 1)) / CGFloat(l.rows)
        let row = i / l.columns
        return CGRect(x: margin + CGFloat(i % l.columns) * (w + gap), y: l.sheet.height - margin - h - CGFloat(row) * (h + gap), width: w, height: h)
    }

    /// 한 장에 여러 쪽을 모읍니다. 그림으로 바꾸지 않고 옮겨 그려 글자가 선명하고 검색도 됩니다.
    public static func gather(_ file: URL, per count: Int, border: Bool = true) throws -> (url: URL, sheets: Int) {
        let doc = try open(file)
        let margin: CGFloat = 24, gap: CGFloat = 10
        guard let first = doc.page(at: 1) else { throw Failure.unreadable(file.lastPathComponent) }
        let l = layout(for: size(first), per: count, margin: margin, gap: gap)
        let url = free(file.deletingLastPathComponent(), "\(file.deletingPathExtension().lastPathComponent) \(count)분할", "pdf")
        var box = CGRect(origin: .zero, size: l.sheet)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw Failure.cannotWrite(url.lastPathComponent) }
        let sheets = (doc.numberOfPages + count - 1) / count
        for s in 0..<sheets {
            ctx.beginPDFPage(nil)
            for i in 0..<count {
                guard let page = doc.page(at: s * count + i + 1) else { break }
                let c = cell(l, i, margin, gap), p = size(page)
                let k = min(c.width / p.width, c.height / p.height)
                ctx.saveGState()
                ctx.translateBy(x: c.midX - p.width * k / 2, y: c.midY - p.height * k / 2)
                ctx.scaleBy(x: k, y: k)
                draw(page, p, in: ctx)
                ctx.restoreGState()
                if border {
                    ctx.setStrokeColor(gray: 0.6, alpha: 1)
                    ctx.setLineWidth(0.5)
                    ctx.stroke(CGRect(x: c.midX - p.width * k / 2, y: c.midY - p.height * k / 2, width: p.width * k, height: p.height * k))
                }
            }
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return (url, sheets)
    }

    /// 쪽마다 한 장씩, 새 폴더에 저장합니다.
    public static func images(_ file: URL, dpi: CGFloat = 200, jpeg: Bool = false) throws -> (folder: URL, count: Int) {
        let doc = try open(file)
        let name = file.deletingPathExtension().lastPathComponent
        let folder = free(file.deletingLastPathComponent(), "\(name) 이미지", nil)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        let digits = String(doc.numberOfPages).count
        for i in 1...max(1, doc.numberOfPages) {
            guard let page = doc.page(at: i) else { throw Failure.unreadable(file.lastPathComponent) }
            let p = size(page), k = dpi / 72
            let url = folder.appending(path: "\(name) \(String(repeating: "0", count: digits - String(i).count))\(i)쪽.\(jpeg ? "jpg" : "png")")
            guard let ctx = CGContext(data: nil, width: Int((p.width * k).rounded()), height: Int((p.height * k).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.cannotWrite(url.lastPathComponent) }
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
            ctx.scaleBy(x: k, y: k)
            draw(page, p, in: ctx)
            guard let image = ctx.makeImage(), let dest = CGImageDestinationCreateWithURL(url as CFURL, (jpeg ? UTType.jpeg : .png).identifier as CFString, 1, nil) else { throw Failure.cannotWrite(url.lastPathComponent) }
            CGImageDestinationAddImage(dest, image, jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary : nil)
            guard CGImageDestinationFinalize(dest) else { throw Failure.cannotWrite(url.lastPathComponent) }
        }
        return (folder, doc.numberOfPages)
    }

    private static func open(_ file: URL) throws -> CGPDFDocument {
        guard let doc = CGPDFDocument(file as CFURL) else { throw Failure.unreadable(file.lastPathComponent) }
        guard doc.isUnlocked else { throw Failure.locked(file.lastPathComponent) }
        guard doc.numberOfPages > 0 else { throw Failure.unreadable(file.lastPathComponent) }
        return doc
    }

    /// 돌려 놓은 쪽은 보이는 방향의 크기로 잽니다.
    private static func size(_ page: CGPDFPage) -> CGSize {
        let b = page.getBoxRect(.cropBox).size
        return page.rotationAngle % 180 == 0 ? b : CGSize(width: b.height, height: b.width)
    }

    private static func draw(_ page: CGPDFPage, _ size: CGSize, in ctx: CGContext) {
        let r = CGRect(origin: .zero, size: size)
        ctx.clip(to: r)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: r, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(page)
    }

    /// 같은 이름이 있으면 뒤에 숫자를 붙여, 있던 파일을 덮어쓰지 않습니다.
    static func free(_ folder: URL, _ name: String, _ ext: String?) -> URL {
        for i in 1... {
            let base = i == 1 ? name : "\(name) \(i)"
            let url = folder.appending(path: ext.map { "\(base).\($0)" } ?? base)
            if !FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { return url }
        }
        fatalError()
    }
}
