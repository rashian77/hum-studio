import Foundation

/// 화성 이론과 진행 사전. 웹앱(index.html) 스크립트 앞부분을 그대로 옮겼다.
enum Theory {
    static let SH = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    static let FL = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]
    static let MAJ = [0, 2, 4, 5, 7, 9, 11], MIN = [0, 2, 3, 5, 7, 8, 10]
    static let NUM = ["I", "II", "III", "IV", "V", "VI", "VII"]
    static let IV: [String: [Int]] = ["": [0, 4, 7], "m": [0, 3, 7], "7": [0, 4, 7, 10], "maj7": [0, 4, 7, 11],
                                      "m7": [0, 3, 7, 10], "m7b5": [0, 3, 6, 10], "dim": [0, 3, 6]]
    static let QN: [String: String] = ["": "", "m": "m", "7": "7", "maj7": "maj7", "m7": "m7", "m7b5": "m7♭5", "dim": "dim"]
    static let FLATKEYS = [5, 10, 3, 8, 1, 6]
    /// 진행 흐름 점수 (완 님 곡 습관과 일반적인 흐름).
    static let T: [String: Double] = [
        "V>I": 3, "VI>ii": 3, "vi>VI": 3, "ii>V": 2.5, "I>iii": 2.5, "iii>IV": 1.5, "iii>vi": 1.5, "vi>ii": 2, "IV>V": 1.5,
        "I>vi": 1.5, "I>IV": 1, "IV>I": 1, "V>vi": 1, "ii>IV": 1, "III>vi": 1.2, "IV>iii": 0.6, "I>III": 1, "IV>bVI": 3,
        "bVI>I": 3, "I>v": 2, "v>IV": 2, "ii>iv": 2, "iv>I": 2, "I>bIII": 1.5, "bIII>iv": 2, "iv>bIII": 1, "bIII>IV": 1.5]
    static let START: [String: Double] = ["I": 1.5, "vi": 1, "ii": 0.7, "IV": 0.7]

    static func tones(_ q: String) -> [Int] { IV[q] ?? [0, 4, 7] }
}

struct Chord: Identifiable, Hashable {
    var id = UUID()
    var s: Int          // 키 으뜸음에서 반음 수
    var q: String       // '', m, 7, maj7, m7, m7b5, dim
    var start: Double   // 박
    var len: Double     // 박
}

struct Preset: Identifiable {
    let id: String, g: String, name: String
    let maj: [String]?, min: [String]?
    var bars: Int? = nil
    let src: String
}

enum Presets {
    static let all: [Preset] = [
        Preset(id: "pop1", g: "pop", name: "두왑 I–vi–IV–V", maj: ["I", "vi", "IV", "V"], min: nil, src: "Open Music Theory, 교재"),
        Preset(id: "pop2", g: "pop", name: "vi–IV–I–V 순환", maj: ["vi", "IV", "I", "V"], min: ["i", "VI", "III", "VII"], src: "Open Music Theory, 교재. 단조는 같은 코드를 나란한조에서 본 표기"),
        Preset(id: "pop3", g: "pop", name: "홉스카치 IV–V–vi–I", maj: ["IV", "V", "vi", "I"], min: ["VI", "VII", "i", "III"], src: "Open Music Theory, 교재"),
        Preset(id: "jazz1", g: "jazz", name: "ii–V–I", maj: ["ii7:1", "V7:1", "Imaj7:2"], min: ["iiø7:1", "V7:1", "i7:2"], src: "Open Music Theory, 교재"),
        Preset(id: "jazz2", g: "jazz", name: "턴어라운드 I–vi–ii–V", maj: ["Imaj7", "vi7", "ii7", "V7"], min: nil, src: "Open Music Theory, 교재"),
        Preset(id: "blues", g: "blues", name: "12마디 블루스", maj: ["I7:4", "IV7:2", "I7:2", "V7:1", "IV7:1", "I7:2"], min: nil, bars: 12, src: "Music Theory for the 21st-Century Classroom. 도미넌트 7th 표기는 이 앱의 선택"),
        Preset(id: "jpop", g: "jpop", name: "왕도 IV△7–V7–iii7–vi", maj: ["IVmaj7", "V7", "iii7", "vi"], min: nil, src: "Wikipedia (Royal road progression)"),
        Preset(id: "andal", g: "flam", name: "안달루시아 i–VII–VI–V", maj: nil, min: ["i", "VII", "VI", "V"], src: "Wikipedia (Andalusian cadence). 단조 키에서 씁니다"),
        Preset(id: "soul1", g: "soul", name: "IV–♭VI–I", maj: ["IVmaj7", "bVImaj7", "Imaj7"], min: nil, src: "Daniel Caesar의 Best Part 자동 분석, 한 곡. 귀로 확인 필요"),
        Preset(id: "soul2", g: "soul", name: "v–IV–♭VI–I 루프", maj: ["v7", "IVmaj7", "bVImaj7", "Imaj7"], min: nil, src: "Best Part 자동 분석, 한 곡. A와 Am 구분은 특히 불확실"),
        Preset(id: "wan1", g: "wan", name: "I–iii–vi–ii–V", maj: ["I", "iii", "vi", "ii", "V"], min: nil, src: "완 님 곡 「욕끈이의 매력」 자동 분석"),
        Preset(id: "wan2", g: "wan", name: "I–IV–vi–ii", maj: ["I", "IV", "vi", "ii"], min: nil, src: "완 님 곡 「Bitch」 자동 분석"),
        Preset(id: "wan3", g: "wan", name: "vi–VI–ii–V", maj: ["vi", "VI", "ii", "V"], min: nil, src: "완 님 곡 「Solo」, 「잊을 수 있을까」 자동 분석 (장조 VI가 ii로 향함)"),
    ]
    static let genres: [(id: String, name: String)] = [
        ("all", "전체"), ("pop", "팝·싱어송라이터"), ("jazz", "재즈"), ("blues", "블루스"), ("jpop", "J팝 왕도"),
        ("flam", "플라멩코·록"), ("soul", "소울·R&B"), ("wan", "완 님 곡 습관")]
    static func genreName(_ g: String) -> String { genres.first { $0.id == g }?.name ?? g }
}

/// 곡 설정: 키, 템포, 박자, 마디 수, 코드 종류. 웹앱의 전역 keyRoot, keyMode, bpm, bpb, feel, bars, style에 해당.
struct Song: Equatable {
    var keyRoot = 4
    var keyMode = 0        // 0 장조, 1 단조
    var bpm = 92
    var bpb = 4
    var feel = 0           // 0 직선 8분, 1 셔플
    var bars = 8
    var style = 0          // 0 장르 기본, 1 3화음으로, 2 7th로
    var interval = "auto"  // auto, h(반 마디), 1, 2 (마디)

    var bt: Double { 60 / Double(bpm) }
    var totalBeats: Double { Double(bars * bpb) }
    var flat: Bool { Theory.FLATKEYS.contains(keyMode == 1 ? (keyRoot + 3) % 12 : keyRoot) }

    func nm(_ pc: Int) -> String { (flat ? Theory.FL : Theory.SH)[((pc % 12) + 12) % 12] }
    func cname(_ c: Chord) -> String { nm(keyRoot + c.s) + (Theory.QN[c.q] ?? c.q) }
    func cname(s: Int, q: String) -> String { nm(keyRoot + s) + (Theory.QN[q] ?? q) }
    var keyName: String { nm(keyRoot) + (keyMode == 1 ? " 단조" : " 장조") }

    static func toTriad(_ q: String) -> String { ["7": "", "maj7": "", "m7": "m", "m7b5": "dim"][q] ?? q }
    func to7(_ s: Int, _ q: String) -> String {
        if q == "m" { return "m7" }
        if q == "dim" { return "m7b5" }
        if q == "" { return (s == 7 || (keyMode == 0 && [2, 4, 9].contains(s))) ? "7" : "maj7" }
        return q
    }
    func styled(_ s: Int, _ q: String) -> String {
        style == 1 ? Song.toTriad(q) : style == 2 ? (Theory.tones(q).count > 3 ? q : to7(s, q)) : q
    }

    private static let numRE = try! NSRegularExpression(
        pattern: #"^(b|#)?(VII|VI|IV|V|III|II|I|vii|vi|iv|v|iii|ii|i)(maj7|M7|m7b5|ø7|ø|°|7)?(?::(\d*\.?\d+))?$"#)

    /// 도수 표기 하나를 {s, q, w}로. 읽을 수 없으면 nil.
    func parseNum(_ tok: String) -> (s: Int, q: String, w: Double)? {
        let t = tok.trimmingCharacters(in: .whitespaces)
        let ns = t as NSString
        guard let m = Song.numRE.firstMatch(in: t, range: NSRange(location: 0, length: ns.length)) else { return nil }
        func g(_ i: Int) -> String? { let r = m.range(at: i); return r.location == NSNotFound ? nil : ns.substring(with: r) }
        let deg = g(2)!, up = deg == deg.uppercased(), idx = Theory.NUM.firstIndex(of: deg.uppercased())!
        let base = keyMode == 1 ? Theory.MIN : Theory.MAJ
        let acc = g(1) == "b" ? -1 : g(1) == "#" ? 1 : 0
        let s = (base[idx] + acc + 12) % 12, x = g(3) ?? ""
        let q: String
        if x == "7" { q = up ? "7" : "m7" }
        else if x == "maj7" || x == "M7" { q = "maj7" }
        else if x == "m7b5" || x == "ø7" || x == "ø" { q = "m7b5" }
        else if x == "°" { q = "dim" }
        else { q = up ? "" : "m" }
        return (s, q, g(4).flatMap(Double.init) ?? 1)
    }

    func roman(_ c: Chord) -> String { roman(s: c.s, q: c.q) }
    func roman(s: Int, q: String) -> String {
        let base = keyMode == 1 ? Theory.MIN : Theory.MAJ
        var i = base.firstIndex(of: s), acc = ""
        if i == nil { i = base.firstIndex(of: (s + 1) % 12); acc = "♭"; if i == nil { i = base.firstIndex(of: (s + 11) % 12); acc = "♯" } }
        guard let i else { return "?" }
        let low = q.hasPrefix("m") || q == "dim"
        var n = Theory.NUM[i]; if low { n = n.lowercased() }
        let suf = ["": "", "m": "", "7": "7", "maj7": "maj7", "m7": "7", "m7b5": "ø7", "dim": "°"][q] ?? ""
        return acc + n + suf
    }

    /// 흐름 점수용 도수 이름 (단조는 나란한조 기준).
    func ml(_ c: Chord) -> String {
        let off = ((c.s - (keyMode == 1 ? 3 : 0)) + 12) % 12, low = c.q.hasPrefix("m") || c.q == "dim"
        let t: [Int: (String, String)] = [0: ("I", "i"), 2: ("II", "ii"), 4: ("III", "iii"), 5: ("IV", "iv"), 7: ("V", "v"),
                                          9: ("VI", "vi"), 10: ("bVII", "bvii"), 8: ("bVI", "bvi"), 3: ("bIII", "biii"), 11: ("VII", "vii")]
        guard let e = t[off] else { return "?" }
        return low ? e.1 : e.0
    }
    func trans(_ p: Chord, _ c: Chord) -> Double {
        let a = ml(p), b = ml(c)
        return Theory.T[a + ">" + b] ?? (a == b ? 0 : 0.3)
    }

    /// 템포에서 코드 변경 간격(박) 추천: 코드 하나가 1–4초, 되도록 1마디.
    func recommend() -> Double {
        let bt = self.bt, opts = [Double(bpb) / 2, Double(bpb), 2 * Double(bpb)]
        let ok = opts.filter { $0 * bt >= 1 && $0 * bt <= 4 }
        if ok.contains(Double(bpb)) { return Double(bpb) }
        if !ok.isEmpty { return ok.dropFirst().reduce(ok[0]) { abs($0 * bt - 2.5) < abs($1 * bt - 2.5) ? $0 : $1 } }
        return opts.dropFirst().reduce(opts[0]) { abs(log($0 * bt / 2.5)) < abs(log($1 * bt / 2.5)) ? $0 : $1 }
    }
    func ivBeats() -> Double {
        switch interval {
        case "auto": return recommend()
        case "h": return Double(bpb) / 2
        default: return (Double(interval) ?? 1) * Double(bpb)
        }
    }
    func intervalLabel(_ b: Double) -> String { b == Double(bpb) / 2 ? "반 마디" : b == Double(bpb) ? "1마디" : "2마디" }

    func build(_ p: Preset, ivB: Double) -> [Chord]? {
        guard let arr = keyMode == 1 ? p.min : p.maj else { return nil }
        let seq = arr.compactMap(parseNum)
        guard !seq.isEmpty else { return nil }
        var out: [Chord] = [], t = 0.0
        let total = totalBeats
        while t < total - 1e-6 {
            for e in seq {
                if t >= total - 1e-6 { break }
                let len = min(e.w * ivB, total - t)
                out.append(Chord(s: e.s, q: styled(e.s, e.q), start: t, len: len))
                t += len
            }
        }
        return out
    }

    func vocab(extra: Bool) -> [(Int, String)] {
        let base: [(Int, String)] = keyMode == 1
            ? [(0, "m"), (3, ""), (5, "m"), (7, "m"), (8, ""), (10, ""), (7, "")]
            : [(0, ""), (2, "m"), (4, "m"), (5, ""), (7, ""), (9, "m")]
        let ex: [(Int, String)] = keyMode == 1
            ? [(2, "dim"), (5, ""), (3, "m"), (8, "m")]
            : [(8, ""), (10, ""), (5, "m"), (3, ""), (7, "m"), (9, ""), (4, ""), (2, ""), (11, "dim")]
        return extra ? base + ex : base
    }
    func like(_ c: Chord, _ s: Int, _ q0: String) -> String {
        c.q.contains("7") ? (Theory.tones(q0).count > 3 ? q0 : to7(s, q0)) : Song.toTriad(q0)
    }

    func posText(_ st: Double) -> String {
        let bar = Int(floor(st / Double(bpb))) + 1, b = st.truncatingRemainder(dividingBy: Double(bpb)) + 1
        return "\(bar)마디 \(b == b.rounded() ? String(Int(b)) : String(format: "%.1f", b))박"
    }
}
