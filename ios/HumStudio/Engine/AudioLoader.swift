import AVFoundation

/// 오디오 파일을 모노 Float로 읽는다. 웹앱처럼 첫 채널만 쓴다.
/// 브라우저는 파일을 오디오 컨텍스트 레이트(보통 48kHz)로 바꿔 분석하므로, targetRate를 주면 같은 레이트로 바꾼다.
enum AudioLoader {
    enum LoadError: LocalizedError {
        case unreadable
        var errorDescription: String? { "이 파일은 읽을 수 없어요. mp3, m4a, wav 파일을 써 주세요." }
    }

    static func load(_ url: URL, targetRate: Double? = 48_000) throws -> (samples: [Float], sampleRate: Double) {
        let file: AVAudioFile
        do { file = try AVAudioFile(forReading: url) } catch { throw LoadError.unreadable }
        let fmt = file.processingFormat
        guard file.length > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(file.length)) else { throw LoadError.unreadable }
        do { try file.read(into: buf) } catch { throw LoadError.unreadable }
        guard let ch = buf.floatChannelData?[0] else { throw LoadError.unreadable }
        let mono = Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength)))
        guard let target = targetRate, abs(fmt.sampleRate - target) > 0.5 else { return (mono, fmt.sampleRate) }
        return (try resample(mono, from: fmt.sampleRate, to: target), target)
    }

    static func resample(_ x: [Float], from: Double, to: Double) throws -> [Float] {
        guard let inF = AVAudioFormat(standardFormatWithSampleRate: from, channels: 1),
              let outF = AVAudioFormat(standardFormatWithSampleRate: to, channels: 1),
              let conv = AVAudioConverter(from: inF, to: outF),
              let inBuf = AVAudioPCMBuffer(pcmFormat: inF, frameCapacity: AVAudioFrameCount(x.count)) else { throw LoadError.unreadable }
        conv.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        conv.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
        inBuf.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { inBuf.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        let cap = AVAudioFrameCount(Double(x.count) * to / from) + 1024
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: outF, frameCapacity: cap) else { throw LoadError.unreadable }
        var fed = false
        var err: NSError?
        let st = conv.convert(to: outBuf, error: &err) { _, status in
            if fed { status.pointee = .endOfStream; return nil }
            fed = true; status.pointee = .haveData; return inBuf
        }
        guard st != .error, let ch = outBuf.floatChannelData?[0] else { throw LoadError.unreadable }
        return Array(UnsafeBufferPointer(start: ch, count: Int(outBuf.frameLength)))
    }
}
