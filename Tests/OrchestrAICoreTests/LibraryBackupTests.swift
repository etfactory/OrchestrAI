import CryptoKit
import Foundation
import Testing

@testable import OrchestrAICore

struct LibraryBackupTests {
    private static let password = "공장 암호 1234"
    private let library = ChatLibrary().adding(Project(name: "공장"))

    @Test func restoresEverythingWithTheSamePassword() throws {
        let backup = try LibraryBackup.make(library, password: Self.password)
        #expect(LibraryBackup.isBackup(backup))
        #expect(backup.range(of: Data("공장".utf8)) == nil)
        #expect(try LibraryBackup.open(backup, password: Self.password) == library)
    }

    @Test func acceptsTheSameKoreanPasswordTypedInAnotherForm() throws {
        let backup = try LibraryBackup.make(library, password: Self.password.decomposedStringWithCanonicalMapping)
        #expect(try LibraryBackup.open(backup, password: Self.password.precomposedStringWithCanonicalMapping) == library)
    }

    @Test func neverMakesTheSameFileTwice() throws {
        #expect(try LibraryBackup.make(library, password: Self.password) != LibraryBackup.make(library, password: Self.password))
    }

    @Test func refusesAWrongPasswordAndADamagedFile() throws {
        let backup = try LibraryBackup.make(library, password: Self.password)
        #expect(throws: LibraryBackupError.wrongPassword) { try LibraryBackup.open(backup, password: "다른 암호 1234") }
        let damaged = backup.dropLast() + [backup[backup.endIndex - 1] ^ 1]
        #expect(throws: LibraryBackupError.wrongPassword) { try LibraryBackup.open(damaged, password: Self.password) }
        #expect(throws: LibraryBackupError.wrongPassword) { try LibraryBackup.open(backup.prefix(25), password: Self.password) }
    }

    @Test func refusesOtherFiles() {
        #expect(throws: LibraryBackupError.notBackup) { try LibraryBackup.open(Data("{}".utf8), password: Self.password) }
    }

    @Test func explainsAnUnusablePassword() {
        #expect(LibraryBackup.problem(with: "짧은암호", repeated: "짧은암호") != nil)
        #expect(LibraryBackup.problem(with: Self.password, repeated: "다른 암호 1234") != nil)
        #expect(LibraryBackup.problem(with: Self.password, repeated: Self.password) == nil)
    }
}
