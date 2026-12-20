#if DEBUG
import AppKit

/// 이 앱의 창만 그림으로 저장합니다. 화면 기록 허락이 필요 없고, 다른 앱의 창은 담기지 않습니다.
@MainActor enum OwnWindows {
    private typealias Capture = @convention(c) (CGRect, CFArray, UInt32) -> Unmanaged<CGImage>?

    static func save(_ numbers: [Int], to path: String) {
        // 최신 SDK에서는 이름이 빠졌지만 시스템에는 남아 있습니다. 시험 앱에서만 씁니다.
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImageFromArray") else { return }
        var ids = numbers.map { UnsafeRawPointer(bitPattern: $0) }
        guard let list = CFArrayCreate(nil, &ids, ids.count, nil),
              let image = unsafeBitCast(symbol, to: Capture.self)(.null, list, 0)?.takeRetainedValue() else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(filePath: path))
    }
}
#endif
