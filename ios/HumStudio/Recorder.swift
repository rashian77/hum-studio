import AVFoundation
import SwiftUI

/// 마이크 입력을 모은다. 오디오 스레드에서 불리므로 잠금으로 보호한다.
final class Capture: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var firstHost: Double?
    private(set) var sampleRate: Double = 48_000

    func reset(sampleRate: Double) {
        lock.lock(); samples = []; firstHost = nil; self.sampleRate = sampleRate; lock.unlock()
    }

    func push(_ buf: AVAudioPCMBuffer, _ when: AVAudioTime) {
        guard let ch = buf.floatChannelData?[0] else { return }
        let n = Int(buf.frameLength)
        lock.lock()
        if firstHost == nil {
            firstHost = when.isHostTimeValid ? AVAudioTime.seconds(forHostTime: when.hostTime) : Recorder.nowHost()
        }
        samples.append(contentsOf: UnsafeBufferPointer(start: ch, count: n))
        lock.unlock()
    }

    /// 모은 소리, 첫 샘플의 호스트 시각(초), 샘플레이트.
    func take() -> (x: [Float], t0: Double?, sr: Double) {
        lock.lock(); defer { lock.unlock() }
        let r = (samples, firstHost, sampleRate)
        samples = []; firstHost = nil
        return r
    }
}

/// 카운트인 녹음과 지연 측정. 웹앱의 $('rec'), finishRec, $('calib')를 옮겼다.
/// 시각은 모두 호스트 시계(초)로 맞춘다: 클릭은 AVAudioPlayerNode.play(at:)로 정한 시각에 울리고,
/// 마이크 버퍼는 탭이 넘겨주는 AVAudioTime.hostTime으로 첫 샘플 시각을 안다.
@MainActor
final class Recorder: ObservableObject {
    enum Mode { case idle, recording, calibrating }

    struct Take {
        let url: URL
        let base: Double     // 녹음 시작부터 카운트인 다음 1마디 1박까지 (초) = REC.base
        let origin: Double   // base + 지연 보정 = REC.origin
        let seconds: Double
    }

    @Published private(set) var mode: Mode = .idle
    @Published private(set) var status = "한 마디 카운트인 뒤 1마디 1박부터 설정한 마디 수만큼 녹음하고 저절로 멈춰요. 처음 한 번은 \"지연 측정\"으로 이어폰과 마이크의 지연을 맞춰 두세요."
    @Published private(set) var isError = false
    @Published private(set) var micDenied = false
    @Published private(set) var lastTake: Take?
    @Published var latencyMs: Int = UserDefaults.standard.integer(forKey: Recorder.latencyKey) {
        didSet {
            let v = min(600, max(-200, latencyMs))
            if v != latencyMs { latencyMs = v; return }
            UserDefaults.standard.set(v, forKey: Recorder.latencyKey)
            if let t = lastTake {
                lastTake = Take(url: t.url, base: t.base, origin: t.base + Double(v) / 1000, seconds: t.seconds)
            }
        }
    }

    /// 화면의 박 표시용: 카운트인 다음 1마디 1박의 호스트 시각, 한 박 길이, 마디당 박 수, 전체 박 수.
    @Published private(set) var beatClock: (t1: Double, bt: Double, bpb: Int, total: Int)?

    static let latencyKey = "hs.latency"
    nonisolated static func nowHost() -> Double { AVAudioTime.seconds(forHostTime: mach_absolute_time()) }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let capture = Capture()
    private var outFormat: AVAudioFormat?
    private var stopWork: DispatchWorkItem?
    private var pending: (t1: Double, bt: Double, bpm: Int)?

    private func say(_ s: String, error: Bool = false) { status = s; isError = error }

    // MARK: 마이크 권한

    private func ensureMic() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: micDenied = false; return true
        case .denied: break
        default:
            if await AVAudioApplication.requestRecordPermission() { micDenied = false; return true }
        }
        micDenied = true
        say("마이크 사용이 꺼져 있어요. 설정 > 앱 > 허밍 코드에서 마이크를 켜 주세요.", error: true)
        return false
    }

    // MARK: 엔진

    private func startEngine() throws {
        let s = AVAudioSession.sharedInstance()
        // 측정 모드: 에코 제거·자동 음량 같은 음성 처리를 끈다 (웹의 echoCancellation:false 등과 같은 뜻).
        try s.setCategory(.playAndRecord, mode: .measurement, options: [.allowBluetoothA2DP, .defaultToSpeaker])
        try? s.setPreferredIOBufferDuration(0.005)
        try s.setActive(true)

        if player.engine == nil { engine.attach(player) }
        let sr = s.sampleRate > 0 ? s.sampleRate : 48_000
        guard let fmt = AVAudioFormat(standardFormatWithSampleRate: sr, channels: 1) else { throw RecError.noOutput }
        engine.connect(player, to: engine.mainMixerNode, format: fmt)
        outFormat = fmt

        let input = engine.inputNode
        let inFmt = input.outputFormat(forBus: 0)
        guard inFmt.sampleRate > 0, inFmt.channelCount > 0 else { throw RecError.noInput }
        capture.reset(sampleRate: inFmt.sampleRate)
        input.removeTap(onBus: 0)
        let cap = capture
        input.installTap(onBus: 0, bufferSize: 1024, format: inFmt) { buf, when in cap.push(buf, when) }
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        player.stop()
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// 클릭들을 한 버퍼로 만들어 지금부터 leadIn초 뒤에 울린다. 돌려주는 값은 첫 클릭의 호스트 시각.
    private func playClicks(at rel: [Double], accents: [Bool], leadIn: Double) throws -> Double {
        guard let fmt = outFormat else { throw RecError.noOutput }
        let x = RecordingMath.clickTrack(times: rel, accents: accents, sampleRate: fmt.sampleRate)
        guard let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(x.count)) else { throw RecError.noOutput }
        buf.frameLength = AVAudioFrameCount(x.count)
        x.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: x.count) }
        player.scheduleBuffer(buf, at: nil)
        let start = Recorder.nowHost() + leadIn
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: start)))
        return start
    }

    private var speakerWarning: String {
        let outs = AVAudioSession.sharedInstance().currentRoute.outputs
        return outs.contains { $0.portType == .builtInSpeaker || $0.portType == .builtInReceiver }
            ? " 지금은 스피커로 클릭이 나와요. 이어폰을 끼면 클릭이 녹음에 덜 섞여요." : ""
    }

    // MARK: 카운트인 녹음

    func record(bpm: Int, bpb: Int, bars: Int) async {
        guard mode == .idle, await ensureMic() else { return }
        let bt = 60.0 / Double(bpm), total = bars * bpb
        do {
            try startEngine()
            let rel = (0..<(bpb + total)).map { Double($0) * bt }
            let acc = (0..<(bpb + total)).map { $0 % bpb == 0 }
            let start = try playClicks(at: rel, accents: acc, leadIn: 0.3)
            let t1 = start + Double(bpb) * bt
            pending = (t1, bt, bpm)
            beatClock = (t1, bt, bpb, total)
            mode = .recording
            say("카운트인 \(bpb)박 뒤 녹음돼요. 약 \(Int((Double(total) * bt).rounded()))초 뒤 저절로 멈춰요." + speakerWarning)
            let work = DispatchWorkItem { [weak self] in Task { @MainActor in self?.finishRecording() } }
            stopWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + (t1 + Double(total) * bt + 0.4 - Recorder.nowHost()), execute: work)
        } catch {
            stopEngine()
            say("마이크를 열지 못했어요. (\(error.localizedDescription))", error: true)
        }
    }

    func finishRecording() {
        guard mode == .recording, let p = pending else { return }
        stopWork?.cancel(); stopWork = nil; pending = nil; beatClock = nil
        let (raw, t0, sr) = capture.take()
        stopEngine()
        mode = .idle
        guard let t0 else { return say("마이크 소리가 들어오지 않았어요. 다시 해 주세요.", error: true) }
        var x = raw
        let base = p.t1 - t0, lat = Double(latencyMs) / 1000
        // 카운트인 클릭이 섞인 앞부분(1박 반 박 전까지)은 지운다. 웹과 같다.
        let cut = Int((base + lat - p.bt / 2) * sr)
        if cut > 0 { for i in 0..<min(cut, x.count) { x[i] = 0 } }
        guard x.count >= Int(sr) else { return say("녹음이 너무 짧아요. 다시 해 주세요.", error: true) }
        do {
            let url = try save(x, sampleRate: Int(sr.rounded()), bpm: p.bpm)
            lastTake = Take(url: url, base: base, origin: base + lat, seconds: Double(x.count) / sr)
            say("녹음했어요. 박 위치는 카운트인에 맞췄어요. 어긋나 보이면 녹음 지연 보정을 바꿔 보세요.")
        } catch {
            say("녹음 파일을 저장하지 못했어요. (\(error.localizedDescription))", error: true)
        }
    }

    private func save(_ x: [Float], sampleRate: Int, bpm: Int) throws -> URL {
        let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
        let dir = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let url = dir.appendingPathComponent("humming-\(bpm)bpm-\(f.string(from: Date())).wav")
        try RecordingMath.wav(x, sampleRate: sampleRate).write(to: url, options: .atomic)
        return url
    }

    // MARK: 지연 측정

    func calibrate() async {
        guard mode == .idle, await ensureMic() else { return }
        let n = 10, iv = 0.6
        do {
            try startEngine()
            let rel = (0..<n).map { Double($0) * iv }
            let start = try playClicks(at: rel, accents: (0..<n).map { $0 < 2 }, leadIn: 0.5)
            let clicks = rel.map { start + $0 }
            mode = .calibrating
            say("클릭이 10번 나와요. 처음 두 번(높은 소리)은 듣기만 하고, 셋째부터 클릭에 맞춰 손뼉을 치거나 \"탁\" 하고 소리 내 주세요." + speakerWarning)
            let wait = start + Double(n) * iv + 0.5 - Recorder.nowHost()
            try? await Task.sleep(for: .seconds(max(0, wait)))
            let (x, t0, sr) = capture.take()
            stopEngine()
            mode = .idle
            guard let t0 else { return say("마이크 소리가 들어오지 않았어요. 다시 해 주세요.", error: true) }
            let on = RecordingMath.onsets(x, sampleRate: sr, t0: t0)
            guard let c = RecordingMath.calibrate(clicks: clicks, onsets: on) else {
                return say("손뼉 소리를 거의 못 찾았어요. 마이크 가까이에서 조금 더 크게 다시 해 주세요.", error: true)
            }
            latencyMs = c.ms
            say("지연을 \(c.ms)ms로 맞췄어요 (손뼉 \(c.claps)번 기준\(c.uneven ? ", 손뼉 간격이 들쭉날쭉해서 한 번 더 재 보길 권해요" : "")).")
        } catch {
            stopEngine()
            mode = .idle
            say("마이크를 열지 못했어요. (\(error.localizedDescription))", error: true)
        }
    }
}

enum RecError: LocalizedError {
    case noInput, noOutput
    var errorDescription: String? {
        switch self {
        case .noInput: "입력 장치를 찾지 못했어요"
        case .noOutput: "소리를 낼 수 없어요"
        }
    }
}
