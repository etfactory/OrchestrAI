import CryptoKit
import Foundation
import Security

enum LibraryKeyError: LocalizedError {
    case missing
    case keychain(OSStatus)

    var errorDescription: String? {
        switch self {
        case .missing: "저장된 대화는 암호화되어 있는데, 키체인에서 열쇠를 찾지 못했습니다."
        case .keychain(let status):
            "키체인의 열쇠를 쓸 수 없습니다. 앱을 다시 열고, 키체인 접근을 묻는 창에서 ‘항상 허용’을 눌러 주세요.\n"
                + (SecCopyErrorMessageString(status, nil) as String? ?? "오류 \(status)")
        }
    }
}

/// 대화 파일을 잠그는 열쇠. 로그인 키체인에 두어 이 Mac의 사용자만 쓸 수 있게 한다.
enum LibraryKey {
    private static var item: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "local.orchestrai.app.library",
            kSecAttrAccount as String: "OrchestrAI",
        ]
    }

    /// 잠긴 파일이 이미 있으면 새 열쇠를 만들지 않는다. 새 열쇠로는 그 파일을 열 수 없다.
    static func load(mayCreate: Bool) throws -> SymmetricKey {
        var found: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found)
        if status == errSecSuccess, let data = found as? Data { return SymmetricKey(data: data) }
        guard status == errSecItemNotFound else { throw LibraryKeyError.keychain(status) }
        guard mayCreate else { throw LibraryKeyError.missing }

        let key = SymmetricKey(size: .bits256)
        let attributes: [String: Any] = [
            kSecValueData as String: key.withUnsafeBytes { Data($0) },
            kSecAttrLabel as String: "OrchestrAI 대화 기록",
        ]
        let added = SecItemAdd(item.merging(attributes) { $1 } as CFDictionary, nil)
        guard added == errSecSuccess else { throw LibraryKeyError.keychain(added) }
        return key
    }
}
