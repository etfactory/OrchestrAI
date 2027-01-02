import Foundation

enum JSONExtractor {
    /// 글에서 처음 나오는 완전한 JSON 객체를 돌려준다. 문자열 안의 중괄호는 무시한다.
    static func firstObject(in text: String) -> Data? {
        guard let start = text.firstIndex(of: "{") else { return nil }
        var depth = 0
        var isInString = false
        var isEscaped = false

        for index in text[start...].indices {
            let character = text[index]
            if isInString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    isInString = false
                }
                continue
            }
            switch character {
            case "\"": isInString = true
            case "{": depth += 1
            case "}":
                depth -= 1
                if depth == 0 { return Data(text[start...index].utf8) }
            default: break
            }
        }
        return nil
    }

    static func decode<Value: Decodable>(_ type: Value.Type, from text: String) throws -> Value {
        guard let data = firstObject(in: text) else { throw AgentError.unreadableResponse }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AgentError.unreadableResponse
        }
    }
}

extension Locale {
    public static let korean = Locale(identifier: "ko_KR")
}

extension Date {
    func korean(_ style: Date.FormatStyle, calendar: Calendar) -> String {
        var style = style.locale(.korean)
        style.timeZone = calendar.timeZone
        return formatted(style)
    }

    func koreanTime(calendar: Calendar) -> String {
        korean(Date.FormatStyle(date: .omitted, time: .shortened), calendar: calendar)
    }
}

extension String {
    /// 앞뒤 공백을 뺀 글. 남는 것이 없으면 nil.
    public var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// `nonBlank`와 같지만, 모델이 JSON null 대신 가끔 쓰는 단어도 nil로 본다.
    var modelValue: String? {
        nonBlank.flatMap { ["null", "없음"].contains($0) ? nil : $0 }
    }

    /// 제어 문자와 글 방향 문자를 뺀 짧은 한 줄. 사용자에게 숨겨지는 내용이 없게 한다.
    public func singleLine(maxLength: Int) -> String {
        let words = split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let visible = words.unicodeScalars.filter {
            !$0.properties.isBidiControl && $0.properties.generalCategory != .control
        }
        return String(String(String.UnicodeScalarView(visible)).prefix(maxLength))
    }
}

extension Date {
    /// 2027-01-02처럼 적은 날짜.
    public func numericDay(calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: self)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
