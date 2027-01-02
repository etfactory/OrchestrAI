import AVFoundation
import Speech

enum AudioError: LocalizedError {
    case needsNewerSystem, noKorean, unreadable, tooLong, noSpeech

    var errorDescription: String? {
        switch self {
        case .needsNewerSystem: "음성을 받아쓰려면 macOS 26 이상이 필요합니다."
        case .noKorean: "이 Mac에 한국어 받아쓰기가 없습니다. 시스템 설정 > 키보드 > 받아쓰기에서 한국어를 켠 뒤 다시 해 주세요."
        case .unreadable: "음성 파일을 열지 못했습니다."
        case .tooLong: "녹음이 너무 깁니다. 3시간까지 받아쓸 수 있습니다."
        case .noSpeech: "말소리를 찾지 못했습니다."
        }
    }
}

/// 음성 파일을 이 Mac 안에서 글로 옮긴다.
public enum AudioTranscriber {
    private static let supported: Set = ["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "qta"]
    private static let korean = Locale(identifier: "ko_KR")
    private static let maxSeconds: Double = 3 * 60 * 60
    private static let pieceSeconds: Double = 20
    private static let windowSeconds: Double = 0.1

    public static func isAudio(_ file: URL) -> Bool { supported.contains(file.pathExtension.lowercased()) }

    /// 받아쓴 비율을 0에서 1로 알린다.
    @concurrent
    public static func text(of file: URL, onProgress: @Sendable (Double) async -> Void) async throws -> String {
        guard #available(macOS 26, *) else { throw AudioError.needsNewerSystem }
        try DocumentReader.requireDownloaded(file)
        // 없는 언어를 내려받지는 않는다. 앱이 스스로 인터넷에 연결하지 않는다는 약속을 지키기 위해서다.
        guard await SpeechTranscriber.installedLocales.contains(where: { $0.identifier == korean.identifier })
        else { throw AudioError.noKorean }
        guard let audio = try? AVAudioFile(forReading: file), audio.length > 0 else { throw AudioError.unreadable }
        let seconds = Double(audio.length) / audio.processingFormat.sampleRate
        guard seconds <= maxSeconds else { throw AudioError.tooLong }

        var texts: [String] = []
        while let piece = try nextPiece(of: audio) {
            texts.append(try await transcribe(piece))
            try Task.checkCancellation()
            await onProgress(Double(audio.framePosition) / Double(audio.length))
        }
        guard let text = texts.compactMap(\.nonBlank).joined(separator: " ").nonBlank else { throw AudioError.noSpeech }
        return text
    }

    /// 긴 녹음을 통째로 넣으면 macOS가 중간의 말을 많이 빠뜨린다. 짧게 나누어 넣으면 거의 빠지지 않는다.
    private static func nextPiece(of audio: AVAudioFile) throws -> AVAudioPCMBuffer? {
        let rate = audio.processingFormat.sampleRate
        let start = audio.framePosition
        let isLast = Double(audio.length - start) <= pieceSeconds * rate
        guard let piece = try read(AVAudioFrameCount(pieceSeconds * rate), from: audio) else { return nil }
        guard !isLast, let samples = piece.floatChannelData?[0] else { return piece }
        let window = Int(rate * windowSeconds)
        let loudness = (0..<Int(piece.frameLength) / window).map { index in
            (index * window..<(index + 1) * window).reduce(Float(0)) { $0 + samples[$1] * samples[$1] }
        }
        // 말하는 도중에 자르지 않도록 뒤쪽 절반에서 가장 조용한 곳까지만 쓰고, 나머지는 다음 조각에서 읽는다.
        let end = quietestWindow(in: loudness) * window
        piece.frameLength = AVAudioFrameCount(end)
        audio.framePosition = start + AVAudioFramePosition(end)
        return piece
    }

    /// 뒤쪽 절반에서 앞뒤까지 함께 보아 가장 조용한 칸의 번호.
    static func quietestWindow(in loudness: [Float]) -> Int {
        let candidates = max(loudness.count / 2, 1)..<max(loudness.count - 1, 2)
        guard loudness.count > candidates.upperBound else { return loudness.count }
        return candidates.min { a, b in
            loudness[a - 1...a + 1].reduce(0, +) < loudness[b - 1...b + 1].reduce(0, +)
        } ?? loudness.count
    }

    private static func read(_ count: AVAudioFrameCount, from audio: AVAudioFile) throws -> AVAudioPCMBuffer? {
        guard audio.framePosition < audio.length else { return nil }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: count) else { throw AudioError.unreadable }
        do { try audio.read(into: buffer, frameCount: count) } catch { throw AudioError.unreadable }
        return buffer.frameLength > 0 ? buffer : nil
    }

    @available(macOS 26, *)
    private static func transcribe(_ piece: AVAudioPCMBuffer) async throws -> String {
        let transcriber = SpeechTranscriber(locale: korean, preset: .transcription)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else { throw AudioError.noKorean }
        let input = AnalyzerInput(buffer: try convert(piece, to: format))
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        return try await withTaskCancellationHandler {
            try await analyzer.start(inputSequence: AsyncStream { continuation in
                continuation.yield(input)
                continuation.finish()
            })
            async let finish: Void = analyzer.finalizeAndFinishThroughEndOfInput()
            var text = ""
            for try await result in transcriber.results { text += String(result.text.characters) }
            try await finish
            return text
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private static func convert(_ piece: AVAudioPCMBuffer, to format: AVAudioFormat) throws -> AVAudioPCMBuffer {
        let ratio = format.sampleRate / piece.format.sampleRate
        // 변환기가 끝에 조금 더 내보낼 수 있어 여유를 둔다.
        let capacity = AVAudioFrameCount(Double(piece.frameLength) * ratio) + 4_096
        guard let converter = AVAudioConverter(from: piece.format, to: format),
            let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity)
        else { throw AudioError.unreadable }
        // 마이크 두 개로 녹음한 파일에서 한쪽 말만 남지 않게 한다.
        converter.downmix = true
        // 변환이 끝날 때까지 이 함수 안에서만 차례로 쓰인다.
        nonisolated(unsafe) var source: AVAudioPCMBuffer? = piece
        var failure: NSError?
        converter.convert(to: output, error: &failure) { _, status in
            defer { source = nil }
            status.pointee = source == nil ? .endOfStream : .haveData
            return source
        }
        guard failure == nil else { throw AudioError.unreadable }
        return output
    }
}
