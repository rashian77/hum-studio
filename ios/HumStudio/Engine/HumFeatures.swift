import Accelerate
import Foundation

/// 허밍 분석. MIDI로 바꾸지 않고, 소리에서 프레임마다 12음 분포를 직접 읽는다.
/// 웹앱 features()와 같은 수치: 16kHz 근처로 줄인 뒤 FFT 2048, hop 512, Hann 창,
/// MIDI 40–85를 1/3 반음 간격으로 훑으며 배음 4개(0.8배씩 감쇠)를 더한다.
struct HumFeatures {
    var CN: [[Float]] = []   // 프레임별 12음 분포 (최댓값 1)
    var WT: [Double] = []    // 프레임 세기 (소리 없는 프레임 0)
    var O: [Double] = []     // 시작점 강도 (평활)
    var P: [(t: Double, o: Double)] = []  // 시작점 후보 (초, 강도)
    var D: [Int] = []        // 지배음
    var RUN: [Float] = []    // 같은 지배음이 이어진 길이 (초)
    var HOP = 0.032, TOFF = 0.128, mxO = 1.0, tA = 0.0, tE = 0.0
    var n: Int { CN.count }

    static func analyze(_ src: [Float], sampleRate: Double) -> HumFeatures? {
        let k = max(1, Int((sampleRate / 16000).rounded()))
        let sr = sampleRate / Double(k)
        let len = min(src.count / k, Int(floor(sr * 60)))
        guard len > 0 else { return nil }
        var x = [Float](repeating: 0, count: len)
        for i in 0..<len { var s = 0.0; for j in 0..<k { s += Double(src[i * k + j]) }; x[i] = Float(s / Double(k)) }

        let N = 2048, H = 512, half = N / 2
        var w = [Float](repeating: 0, count: N)
        for i in 0..<N { w[i] = Float(0.5 - 0.5 * cos(2 * Double.pi * Double(i) / Double(N))) }
        var f = HumFeatures()
        f.HOP = Double(H) / sr; f.TOFF = Double(half) / sr
        guard let setup = vDSP_DFT_zop_CreateSetup(nil, vDSP_Length(N), .FORWARD) else { return nil }
        defer { vDSP_DFT_DestroySetup(setup) }

        var re = [Float](repeating: 0, count: N), im = [Float](repeating: 0, count: N)
        var ore = [Float](repeating: 0, count: N), oim = [Float](repeating: 0, count: N)
        var mag = [Float](repeating: 0, count: half)
        let zeros = [Float](repeating: 0, count: N)
        // 각 1/3 반음 음높이의 배음 빈과 그 음이름 (프레임마다 같으므로 미리 계산)
        var probes: [(pc: Int, bins: [(b: Int, g: Double)])] = []
        var m = 40.0
        while m < 85 {
            let f0 = 440 * pow(2, (m - 69) / 12)
            var bins: [(Int, Double)] = []
            for h in 1...4 {
                let b = Int((f0 * Double(h) * Double(N) / sr).rounded())
                if b + 1 < half && b >= 1 { bins.append((b, pow(0.8, Double(h - 1)))) }
            }
            probes.append(((Int(m.rounded()) % 12 + 12) % 12, bins))
            m += 1.0 / 3.0
        }

        var frames: [[Float]] = [], rms: [Double] = []
        var p = 0
        while p + N <= len {
            var e = 0.0
            for i in 0..<N { let v = x[p + i]; e += Double(v) * Double(v); re[i] = v * w[i] }
            vDSP_DFT_Execute(setup, re, zeros, &ore, &oim)
            for i in 0..<half { mag[i] = Float((Double(ore[i]) * Double(ore[i]) + Double(oim[i]) * Double(oim[i])).squareRoot()) }
            var c = [Float](repeating: 0, count: 12)
            for pr in probes {
                var s = 0.0
                for (b, g) in pr.bins { s += g * Double(max(mag[b - 1], mag[b], mag[b + 1])) }
                if s > Double(c[pr.pc]) { c[pr.pc] = Float(s) }
            }
            frames.append(c); rms.append((e / Double(N)).squareRoot())
            p += H
        }
        _ = im
        let n = frames.count
        guard n >= 10 else { return nil }
        let mx = rms.max()!, fl = rms.sorted()[Int(floor(Double(n) * 0.15))]
        let th = min(max(fl * 2.5, 0.12 * mx), 0.35 * mx)
        for i in 0..<n {
            let c = frames[i], mm = c.max()!, d = mm == 0 ? 1 : mm
            f.CN.append(c.map { Float(Double($0) / Double(d)) })
            f.WT.append(rms[i] > th ? rms[i] / mx : 0)
        }
        var O = [Double](repeating: 0, count: n)
        for i in 0..<n where f.WT[i] != 0 && i > 0 {
            var r = 0.0
            for q in 0..<12 { r += max(0, Double(f.CN[i][q]) - Double(f.CN[i - 1][q])) * 0.5 }
            r += max(0, (rms[i] - rms[max(0, i - 2)]) / mx) * 4
            if f.WT[i - 1] == 0 { r += 3 }
            O[i] = r
        }
        f.O = (0..<n).map { i in 0.25 * (i > 0 ? O[i - 1] : 0) + 0.5 * O[i] + 0.25 * (i + 1 < n ? O[i + 1] : 0) }
        let act = (0..<n).filter { f.WT[$0] != 0 }
        guard let lastAct = act.last else { return nil }
        let mxO = f.O.max()!
        f.mxO = mxO == 0 ? 1 : mxO
        for i in 1..<(n - 1) where f.O[i] > 0.2 * f.mxO && f.O[i] >= f.O[i - 1] && f.O[i] > f.O[i + 1] {
            let t = 1.5 * f.TOFF + Double(i) * f.HOP - 0.04
            if let l = f.P.last, t - l.t < 0.1 { if f.O[i] > l.o { f.P[f.P.count - 1] = (t, f.O[i]) } }
            else { f.P.append((t, f.O[i])) }
        }
        guard f.P.count >= 3 else { return nil }
        f.tA = f.P[0].t
        f.tE = f.TOFF + Double(lastAct + 1) * f.HOP
        f.D = f.CN.map { c in c.firstIndex(of: c.max()!)! }
        f.RUN = [Float](repeating: 0, count: n)
        var i = 0
        while i < n {
            if f.WT[i] == 0 { i += 1; continue }
            var j = i
            while j + 1 < n && f.WT[j + 1] != 0 && f.D[j + 1] == f.D[i] { j += 1 }
            let dur = Float(Double(j - i + 1) * f.HOP)
            for q in i...j { f.RUN[q] = dur }
            i = j + 1
        }
        return f
    }

    /// 허밍으로 키 추정 (으뜸음, 0 장조 / 1 단조). 웹앱 guessKey().
    func guessKey() -> (root: Int, mode: Int) {
        var m = [Double](repeating: 0, count: 12), e = m, tot = 0.0
        for i in 0..<n where WT[i] != 0 {
            for p in 0..<12 { let c = Double(CN[i][p]), v = WT[i] * c * c; m[p] += v; e[p] += v; tot += v }
            if i + 1 >= n || WT[i + 1] == 0 {
                for j in max(0, i - 4)...i { for p in 0..<12 { let c = Double(CN[j][p]); e[p] += 1.5 * WT[j] * c * c } }
            }
        }
        let et = e.reduce(0, +)
        var best = (-9.0, 0, 0)
        guard tot > 0, et > 0 else { return (0, 0) }
        for r in 0..<12 {
            let ins = Theory.MAJ.reduce(0.0) { $0 + m[(r + $1) % 12] } / tot
            let mj = ins + 0.3 * e[r] / et * 1.25, mn = ins + 0.3 * e[(r + 9) % 12] / et
            if mj > best.0 { best = (mj, r, 0) }
            if mn > best.0 { best = (mn, (r + 9) % 12, 1) }
        }
        return (best.1, best.2)
    }

    /// 시작점들이 박 격자(bpm, 느낌, 1박 시각 l0)에 얼마나 붙는지. 웹앱 gscore().
    func gscore(bpm: Int, feel: Int, l0: Double) -> Double {
        let bt = 60 / Double(bpm), pos: [Double] = feel == 1 ? [0, 2.0 / 3] : [0, 0.5]
        var sc = 0.0, sw = 0.0
        for x in P {
            let w = (x.o / mxO).squareRoot()
            let p = (((x.t - l0) / bt).truncatingRemainder(dividingBy: 1) + 1).truncatingRemainder(dividingBy: 1)
            var d = 1.0
            for q in pos { let dd = min(abs(p - q), 1 - abs(p - q)); if dd < d { d = dd } }
            sc += w * exp(-((d / 0.07) * (d / 0.07))); sw += w
        }
        return sw > 0 ? sc / sw : 0
    }

    /// 허밍으로 템포 추정. 웹앱 guessGrid().
    func guessGrid() -> (bpm: Int, feel: Int) {
        var best = (sc: -9.0, bpm: 100, feel: 0)
        for b in 50...150 {
            let bt = 60 / Double(b)
            for f in [0, 1] {
                for k in 0..<16 {
                    let l = tA - bt + Double(k) / 16 * bt
                    let sc = gscore(bpm: b, feel: f, l0: l) - 0.1 * abs(log2(Double(b) / 95)) - (f == 1 ? 0.05 : 0)
                    if sc > best.sc { best = (sc, b, f) }
                }
            }
        }
        return (best.bpm, best.feel)
    }
}
