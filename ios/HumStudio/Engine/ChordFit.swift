import Foundation

/// 코드 구간과 허밍의 적합도. 웹앱 recalc(), bw(), fitRange(), alts(), avgFit().
struct ChordFit {
    struct Result { let fit: Double; let den: Double; let miss: [Double] }
    struct Alt { let chord: Chord; let fit: Double; let score: Double; let habit: Double }

    let hum: HumFeatures
    let song: Song
    let origin: Double   // 1마디 1박의 시각 (초, 녹음/파일 기준)

    /// 1마디 1박 위치. base는 녹음이면 REC.origin(base+지연), 파일이면 첫 소리 - (첫 소리 박 - 1)박.
    /// auto면 ±2/32박 안에서 시작점이 격자에 가장 잘 붙는 곳으로 옮긴다. (origin, 옮긴 초)
    static func origin(hum: HumFeatures, song: Song, base: Double, offsetMs: Double, auto: Bool) -> (Double, Double?) {
        var l = base + offsetMs / 1000
        guard auto else { return (l, nil) }
        let bt = song.bt
        var bs = -9.0, bd = 0.0
        for k in -2...2 {
            let d = Double(k) / 32 * bt
            let s = hum.gscore(bpm: song.bpm, feel: song.feel, l0: l + d) - 0.03 * Double(abs(k))
            if s > bs { bs = s; bd = d }
        }
        l += bd
        return (l, bd)
    }

    func span(_ c: Chord) -> (Double, Double) { (origin + c.start * song.bt, origin + (c.start + c.len) * song.bt) }

    /// 박 무게: 박 사이 1, 1박 2, 3박(4/4) 1.5, 나머지 1.2.
    func bw(_ t: Double) -> Double {
        let bpb = Double(song.bpb)
        let pos = (t - origin) / song.bt
        let bp = (pos.truncatingRemainder(dividingBy: bpb) + bpb).truncatingRemainder(dividingBy: bpb)
        let fr = bp - floor(bp)
        if fr > 0.2 && fr < 0.8 { return 1 }
        let k = Int(bp.rounded()) % song.bpb
        return song.bpb == 4 ? [2, 1.2, 1.5, 1.2][k] : [2, 1.2, 1.2][k]
    }

    func fitRange(_ a: Double, _ b: Double, _ c: Chord) -> Result? {
        let iv = Theory.tones(c.q)
        let tones = Set(iv.map { (song.keyRoot + c.s + $0) % 12 })
        let sev = iv.count > 3 ? (song.keyRoot + c.s + iv[3]) % 12 : -1
        let n = hum.n
        let i0 = max(0, Int(ceil((a - hum.TOFF) / hum.HOP))), i1 = min(n - 1, Int(floor((b - hum.TOFF) / hum.HOP)))
        var num = 0.0, den = 0.0, miss = [Double](repeating: 0, count: 12)
        if i0 <= i1 {
            for i in i0...i1 {
                if hum.WT[i] == 0 { continue }
                let t = hum.TOFF + Double(i) * hum.HOP
                if t < a || t >= b { continue }
                let bwt = bw(t), W = hum.WT[i] * bwt * (1 + min(1, Double(hum.RUN[i]) / 0.6))
                var tot = 0.0, ins = 0.0
                for p in 0..<12 {
                    let v = pow(Double(hum.CN[i][p]), 1.5)
                    tot += v
                    if tones.contains(p) { ins += (p == sev ? 0.7 : 1) * v }
                }
                let Di = hum.D[i]
                var h = 0.35 * (tot != 0 ? ins / tot : 0) + 0.65 * (tones.contains(Di) ? 1 : 0)
                if !tones.contains(Di) {
                    // 강박의 코드 밖 음이 곧바로 2반음 안의 코드음으로 풀리면 경과음으로 보고 절반 인정
                    if bwt >= 1.5 {
                        var j = i + 1
                        while j <= i + 13 && j < n {
                            if hum.WT[j] != 0 && hum.D[j] != Di {
                                let dd = min((hum.D[j] - Di + 12) % 12, (Di - hum.D[j] + 12) % 12)
                                if tones.contains(hum.D[j]) && dd <= 2 { h = max(h, 0.5) }
                                break
                            }
                            j += 1
                        }
                    }
                    miss[Di] += W * (1 - h)
                }
                num += W * h; den += W
            }
        }
        return den > 0 ? Result(fit: num / den, den: den, miss: miss) : nil
    }

    func fit(_ c: Chord) -> Result? { let (a, b) = span(c); return fitRange(a, b, c) }

    func avgFit(_ chords: [Chord]) -> Double? {
        var n = 0.0, d = 0.0
        for c in chords { if let r = fit(c) { n += r.fit * r.den; d += r.den } }
        return d > 0 ? n / d : nil
    }

    /// 적합도가 낮은 코드의 대안 최대 3개. wmel: 1이면 허밍 일치만, 0이면 진행 흐름(습관)만 본다.
    func alts(_ tl: [Chord], _ i: Int, wmel: Double, extra: Bool) -> [Alt] {
        let c = tl[i]
        guard let cr = fit(c) else { return [] }
        let prev = i > 0 ? tl[i - 1] : nil, next = i + 1 < tl.count ? tl[i + 1] : nil
        let (a, b) = span(c)
        var out: [(Alt, Int)] = []
        for (k, (s, q0)) in song.vocab(extra: extra).enumerated() {
            let q = song.like(c, s, q0)
            if s == c.s && q == c.q { continue }
            let cand = Chord(s: s, q: q, start: c.start, len: c.len)
            guard let r = fitRange(a, b, cand) else { continue }
            let habit = (prev.map { song.trans($0, cand) } ?? (Theory.START[song.ml(cand)] ?? 0.3))
                + (next.map { song.trans(cand, $0) } ?? 1.5)
            out.append((Alt(chord: cand, fit: r.fit, score: wmel * r.fit + (1 - wmel) * min(1, habit / 6), habit: habit), k))
        }
        out.sort { $0.0.score != $1.0.score ? $0.0.score > $1.0.score : $0.1 < $1.1 }
        return out.map(\.0).filter { $0.fit > cr.fit + 0.03 }.prefix(3).map { $0 }
    }

    static func level(_ f: Double) -> (key: String, text: String) {
        f >= 0.75 ? ("good", "잘 맞음") : f >= 0.55 ? ("warn", "보통") : ("bad", "어긋남")
    }
}
