import Foundation
import Security

/// 앱이 관리자 도우미에게 부탁할 수 있는 일은 이것이 전부입니다.
@objc public protocol RippleHelperProtocol {
    func begin(seconds: Int, batteryFloor: Int, reply: @escaping @Sendable (String?) -> Void)
    func renew(reply: @escaping @Sendable (Bool, Int, String?) -> Void)
    func end(reply: @escaping @Sendable () -> Void)
    func version(reply: @escaping @Sendable (String) -> Void)
    /// 앱이 새 버전으로 바뀌었을 때, 새 도우미로 다시 켜지도록 끝냅니다.
    func retire(reply: @escaping @Sendable () -> Void)
}

public enum HelperLink {
    public static let appID = "com.indextrown.Ripple"
    public static let helperID = "com.indextrown.Ripple.Helper"
    public static let plist = helperID + ".plist"

    /// 같은 개발팀이 서명한 `identifier`만 통과시키는 조건. 팀은 내 서명에서 읽습니다.
    public static func requirement(for identifier: String) -> String? {
        var code: SecCode?, still: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &still) == errSecSuccess, let still,
              SecCodeCopySigningInformation(still, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String else { return nil }
        return "anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\""
    }
}
