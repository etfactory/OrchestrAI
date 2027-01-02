import CryptoKit
import Foundation

/// 대화 기록, 백업, 문서 색인이 함께 쓰는 암호화.
enum LibraryCipher {
    static func seal(_ value: some Encodable, with key: SymmetricKey) throws -> Data {
        try ChaChaPoly.seal(JSONEncoder().encode(value), using: key).combined
    }

    /// 열쇠가 다르거나 내용이 바뀌었으면 실패한다.
    static func open(_ sealed: Data, with key: SymmetricKey) throws -> Data {
        try ChaChaPoly.open(ChaChaPoly.SealedBox(combined: sealed), using: key)
    }
}
