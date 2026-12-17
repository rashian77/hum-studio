import Foundation

/// 녹음과 지연 측정에 쓰는 계산. 웹앱(index.html)의 onsets, median, wav, 클릭 소리와 같은 방식이다.
enum RecordingMath {
    /// 클릭 한 번: 강박 1600Hz, 나머지 1000Hz. 2ms 동안 0.35까지 올리고 50ms에 0.001까지 지수로 줄인다.
    static func click(accent: Bool, sampleRate: Double) -> [Float] {
        let f = accent ? 1600.0 : 1000.0
        let n = Int(sampleRate * 0.06)
        let attack = 0.002, decayEnd = 0.05, peak = 0.35, floor = 0.001
        var out = [Float](repeating: 0, count: n)
        for i in 0..<n {
            let t = Double(i) / sampleRate
            let g: Double
            if t < attack { g = peak * t / attack }
            else if t < decayEnd { g = peak * pow(floor / peak, (t - attack) / (decayEnd - attack)) }
            else { g = 0 }
            out[i] = Float(g * sin(2 * .pi * f * t))
        }
        return out
    }

    /// 클릭을 주어진 시각(초)에 놓은 하나의 버퍼. 첫 시각이 0이 되도록 놓는다.
    static func clickTrack(times: [Double], accents: [Bool], sampleRate: Double, tail: Double = 0.1) -> [Float] {
        guard let last = times.max() else { return [] }
        var out = [Float](repeating: 0, count: Int((last + tail) * sampleRate) + 1)
        for (k, t) in times.enumerated() {
            let c = click(accent: accents[k], sampleRate: sampleRate)
            let s = Int((t * sampleRate).rounded())
            for i in 0..<c.count where s + i < out.count { out[s + i] += c[i] }
        }
        return out
    }

    /// 소리 시작점(초, 버퍼 첫 샘플 기준 + t0). 5ms 단위 최대 진폭이 최댓값의 30%를 넘는 순간, 80ms 안의 재검출은 무시.
    static func onsets(_ x: [Float], sampleRate sr: Double, t0: Double = 0) -> [Double] {
        let hop = max(1, Int((sr * 0.005).rounded()))
        var env: [Float] = []
        env.reserveCapacity(x.count / hop + 1)
        var i = 0
        while i + hop <= x.count {
            var e: Float = 0
            for j in 0..<hop { e = max(e, abs(x[i + j])) }
            env.append(e)
            i += hop
        }
        let mx = env.max() ?? 0
        if mx < 0.01 { return [] }
        let th = mx * 0.3
        var out: [Double] = []
        var last = -1
        for k in 1..<max(1, env.count) where env[k] > th && env[k - 1] <= th && (last < 0 || k - last > 16) {
            out.append(t0 + Double(k * hop) / sr)
            last = k
        }
        return out
    }

    static func median(_ a: [Double]) -> Double {
        let b = a.sorted(), m = b.count / 2
        return b.count % 2 == 1 ? b[m] : (b[m - 1] + b[m]) / 2
    }

    struct Calibration { let ms: Int; let claps: Int; let uneven: Bool }

    /// 셋째 클릭부터 가장 가까운 손뼉(-150ms~+450ms)과의 차이를 모아 중앙값을 5ms 단위로 반올림한다. 손뼉이 4번 미만이면 nil.
    static func calibrate(clicks: [Double], onsets on: [Double]) -> Calibration? {
        var d: [Double] = []
        for k in 2..<clicks.count {
            var best: Double?
            for t in on {
                let dd = t - clicks[k]
                if dd > -0.15 && dd < 0.45 && (best == nil || abs(dd) < abs(best!)) { best = dd }
            }
            if let best { d.append(best) }
        }
        guard d.count >= 4 else { return nil }
        let m = median(d), spread = median(d.map { abs($0 - m) })
        return Calibration(ms: Int((m * 1000 / 5).rounded()) * 5, claps: d.count, uneven: spread > 0.04)
    }

    /// 16비트 모노 WAV.
    static func wav(_ x: [Float], sampleRate: Int) -> Data {
        var d = Data(capacity: 44 + x.count * 2)
        func u32(_ v: UInt32) { var le = v.littleEndian; d.append(Data(bytes: &le, count: 4)) }
        func u16(_ v: UInt16) { var le = v.littleEndian; d.append(Data(bytes: &le, count: 2)) }
        d.append(contentsOf: Array("RIFF".utf8)); u32(UInt32(36 + x.count * 2))
        d.append(contentsOf: Array("WAVE".utf8)); d.append(contentsOf: Array("fmt ".utf8))
        u32(16); u16(1); u16(1); u32(UInt32(sampleRate)); u32(UInt32(sampleRate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(UInt32(x.count * 2))
        var pcm = [Int16](repeating: 0, count: x.count)
        for i in 0..<x.count { pcm[i] = Int16((max(-1, min(1, x[i])) * 32767).rounded(.towardZero)) }
        for i in 0..<pcm.count { pcm[i] = pcm[i].littleEndian }
        pcm.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }
}
