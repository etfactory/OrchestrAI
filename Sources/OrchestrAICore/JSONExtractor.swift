import Foundation

enum JSONExtractor {
    /// Returns the first complete JSON object in the text, ignoring braces inside strings.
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

extension String {
    /// The trimmed text, or nil when nothing is left.
    var nonBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Like `nonBlank`, but also nil for the words the model sometimes writes instead of a JSON null.
    var modelValue: String? {
        nonBlank.flatMap { ["null", "없음"].contains($0) ? nil : $0 }
    }

    /// One short line without control or text-direction characters, so that nothing in it is hidden from the user.
    func singleLine(maxLength: Int) -> String {
        let words = split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let visible = words.unicodeScalars.filter {
            !$0.properties.isBidiControl && $0.properties.generalCategory != .control
        }
        return String(String(String.UnicodeScalarView(visible)).prefix(maxLength))
    }
}
