import Foundation

extension String {
    /// 답장에 딸려 온 상대방의 글을 뺀 내용. 상대방의 약속을 사용자의 약속으로 착각하지 않게 한다.
    var withoutQuotedMail: String {
        split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .prefix { !Self.startsQuote($0) }
            .filter { !$0.drop(while: \.isWhitespace).hasPrefix(">") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 메일 앱마다 인용 앞에 붙이는 줄의 모양이 다르다.
    private static func startsQuote(_ line: Substring) -> Bool {
        line.contains(/(wrote|님이 작성):\s*$/)
            || line.contains(/^\s*\d{4}.*작성:\s*$/)
            || line.contains(/^\s*-{2,}\s*(Original Message|Forwarded message|원본 메시지|전달된 메시지)/.ignoresCase())
            || line.contains(/^\s*(Begin forwarded message|전달된 메시지의 시작):/)
            || line.contains(/^\s*(From|보낸 ?사람):\s/)
    }
}
