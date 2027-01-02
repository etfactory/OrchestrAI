import CommonCrypto
import CryptoKit
import Foundation

public enum LibraryBackupError: LocalizedError, Equatable {
    case notBackup, wrongPassword, unreadable, keyNotMade

    public var errorDescription: String? {
        switch self {
        case .notBackup: "OrchestrAI 백업 파일이 아닙니다."
        case .wrongPassword: "암호가 다르거나 파일이 손상되었습니다."
        case .unreadable: "백업의 내용을 읽지 못했습니다. 더 새로운 버전의 OrchestrAI에서 만든 백업일 수 있습니다."
        case .keyNotMade: "암호로 열쇠를 만들지 못했습니다. 다시 시도해 주세요."
        }
    }
}

/// 사용자가 정한 암호로 잠근 백업. 키체인의 열쇠와 상관없이 다른 Mac에서도 열 수 있다.
public enum LibraryBackup {
    public static let fileExtension = "orchestraibackup"
    private static let minPasswordLength = 8
    private static let header = Data("OrchestrAI-Backup-1\n".utf8)
    private static let saltLength = 16
    private static let keyLength = 32
    /// 암호를 하나씩 넣어 보는 공격을 느리게 한다. 바꾸면 예전 백업을 열 수 없으므로 `header`의 번호도 올려야 한다.
    private static let rounds: UInt32 = 600_000

    /// 쓸 수 없는 암호이면 그 이유.
    public static func problem(with password: String, repeated: String) -> String? {
        if password.count < minPasswordLength { return "암호를 \(minPasswordLength)자 이상으로 정해 주세요." }
        return password == repeated ? nil : "두 암호가 서로 다릅니다."
    }

    public static func isBackup(_ data: Data) -> Bool { data.starts(with: header) }

    public static func make(_ library: ChatLibrary, password: String) throws -> Data {
        let salt = SymmetricKey(size: .init(bitCount: saltLength * 8)).withUnsafeBytes { Data($0) }
        return try header + salt + LibraryCipher.seal(library, with: key(from: password, salt: salt))
    }

    public static func open(_ data: Data, password: String) throws -> ChatLibrary {
        guard isBackup(data) else { throw LibraryBackupError.notBackup }
        let body = data.dropFirst(header.count)
        let key = try key(from: password, salt: Data(body.prefix(saltLength)))
        guard let json = try? LibraryCipher.open(Data(body.dropFirst(saltLength)), with: key) else {
            throw LibraryBackupError.wrongPassword
        }
        guard let library = try? JSONDecoder().decode(ChatLibrary.self, from: json) else {
            throw LibraryBackupError.unreadable
        }
        return library
    }

    private static func key(from password: String, salt: Data) throws -> SymmetricKey {
        // 같은 한글도 입력한 곳에 따라 다르게 저장될 수 있어 한 가지 형태로 맞춘다.
        let password = Array(password.precomposedStringWithCanonicalMapping.utf8).map(CChar.init(bitPattern:))
        let salt = Array(salt)
        var derived = [UInt8](repeating: 0, count: keyLength)
        let status = CCKeyDerivationPBKDF(
            CCPBKDFAlgorithm(kCCPBKDF2), password, password.count, salt, salt.count,
            CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &derived, derived.count)
        guard status == kCCSuccess else { throw LibraryBackupError.keyNotMade }
        return SymmetricKey(data: derived)
    }
}
