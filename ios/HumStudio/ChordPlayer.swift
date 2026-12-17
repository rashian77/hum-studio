import AVFoundation
import SwiftUI

/// 허밍과 코드 반주를 맞춰 들려준다. 반주 소리는 웹앱 play()와 같은 간단한 합성음:
/// 코드음은 삼각파(0.03초씩 엇갈려), 베이스는 한 옥타브 아래 사인파, 코드 길이는 0.4–3초.
@MainActor
final class ChordPlayer: ObservableObject {
    @Published private(set) var playing = false
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private var token = 0
    private(set) var startHost = 0.0, t0 = 0.0   // 재생 시작의 호스트 시각, 그때의 녹음 시각

    /// 지금 재생 중인 녹음 시각(초). 재생 중이 아니면 nil.
    func position() -> Double? { playing ? Recorder.nowHost() - startHost + t0 : nil }

    func play(_ m: StudioModel, withHum: Bool, click: Bool) {
        stop()
        let song = m.song, bt = song.bt
        let sr = withHum ? m.sampleRate : 48_000
        // 한 마디 앞부터(카운트인 자리) 마지막 마디 끝 + 1초까지
        let start = withHum ? max(0, m.origin - Double(song.bpb) * bt) : m.origin - Double(song.bpb) * bt
        let end = m.origin + song.totalBeats * bt + 1
        let n = Int((end - start) * sr)
        guard n > 0 else { return }
        var x = [Float](repeating: 0, count: n)
        if withHum {
            let off = Int((start * sr).rounded())
            for i in 0..<n where off + i < m.samples.count && off + i >= 0 { x[i] = m.samples[off + i] }
        }
        func hz(_ midi: Int) -> Double { 440 * pow(2, Double(midi - 69) / 12) }
        func tone(_ f: Double, _ t: Double, _ d: Double, tri: Bool, _ v: Double) {
            let s0 = Int(((t - start) * sr).rounded()), len = Int(d * sr)
            for i in 0..<len {
                let k = s0 + i
                guard k >= 0, k < n else { continue }
                let u = Double(i) / sr
                let g = u < 0.02 ? v * u / 0.02 : v * pow(0.0008 / v, (u - 0.02) / max(0.001, d - 0.02))
                let ph = (f * u).truncatingRemainder(dividingBy: 1)
                let w = tri ? 4 * abs(ph - 0.5) - 1 : sin(2 * .pi * ph)
                x[k] += Float(g * w)
            }
        }
        for c in m.timeline {
            let r = 48 + ((song.keyRoot + c.s) % 12), t = m.origin + c.start * bt, d = min(max(0.4, c.len * bt), 3)
            for (k, iv) in Theory.tones(c.q).enumerated() { tone(hz(r + iv), t + Double(k) * 0.03, d, tri: true, 0.11) }
            tone(hz(r - 12), t, d, tri: false, 0.16)
        }
        if click {
            for k in -song.bpb..<Int(song.totalBeats) {
                let c = RecordingMath.click(accent: ((k % song.bpb) + song.bpb) % song.bpb == 0, sampleRate: sr)
                let s0 = Int(((m.origin + Double(k) * bt - start) * sr).rounded())
                for i in 0..<c.count where s0 + i >= 0 && s0 + i < n { x[s0 + i] += c[i] * 0.6 }
            }
        }
        for i in 0..<n { x[i] = max(-1, min(1, x[i])) }

        do {
            let s = AVAudioSession.sharedInstance()
            try s.setCategory(.playback, mode: .default)
            try s.setActive(true)
            guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1),
                  let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(n)) else { return }
            buf.frameLength = AVAudioFrameCount(n)
            x.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: n) }
            if node.engine == nil { engine.attach(node) }
            engine.connect(node, to: engine.mainMixerNode, format: fmt)
            if !engine.isRunning { engine.prepare(); try engine.start() }
            token += 1
            let my = token
            node.scheduleBuffer(buf, at: nil, options: []) { [weak self] in
                Task { @MainActor in if self?.token == my { self?.playing = false } }
            }
            let h = Recorder.nowHost() + 0.1
            node.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: h)))
            startHost = h; t0 = start; playing = true
        } catch {
            playing = false
        }
    }

    func stop() {
        token += 1
        node.stop()
        if engine.isRunning { engine.stop() }
        playing = false
    }
}
