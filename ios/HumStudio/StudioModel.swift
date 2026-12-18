import Foundation
import SwiftUI

/// 녹음(또는 불러온 파일) 하나에 코드를 입히는 작업 상태. 웹앱의 recalc(), refresh(), usePreset()과 타임라인 편집.
@MainActor
final class StudioModel: ObservableObject {
    let hum: HumFeatures
    let samples: [Float]
    let sampleRate: Double
    let recOrigin: Double?     // 녹음이면 카운트인에서 구한 1박 위치 (REC.origin = base + 지연)
    let sourceName: String

    @Published var song: Song { didSet { songChanged(from: oldValue) } }
    @Published var timeline: [Chord] = []
    @Published var wmel = 0.7
    @Published var extra = false
    @Published var firstBeat = 1 { didSet { if firstBeat != oldValue { recalc() } } }
    @Published var offsetMs = 0.0 { didSet { if offsetMs != oldValue { recalc() } } }
    @Published var autoAlign: Bool { didSet { if autoAlign != oldValue { recalc() } } }
    @Published var genre = "all"
    @Published private(set) var origin = 0.0
    @Published private(set) var shift: Double?
    @Published var message = ""
    /// 분석 직후 한 번 추정한 키. 지금 키와 다르면 바꿀지 묻는다 (저절로 바꾸지 않는다).
    @Published var keySuggestion: (root: Int, mode: Int)?
    private(set) var lastPreset: Preset?

    var fit: ChordFit { ChordFit(hum: hum, song: song, origin: origin) }
    var isRecording: Bool { recOrigin != nil }

    init(hum: HumFeatures, samples: [Float], sampleRate: Double, recOrigin: Double?, sourceName: String, song: Song) {
        self.hum = hum; self.samples = samples; self.sampleRate = sampleRate
        self.recOrigin = recOrigin; self.sourceName = sourceName
        self.song = song
        // 녹음은 카운트인으로 박을 정했으므로 자동 맞춤을 끈다(웹앱과 같음). 파일은 켠다.
        self.autoAlign = recOrigin == nil
        recalc()
        usePreset(Presets.all[0])
        let k = hum.guessKey()
        if k.root != song.keyRoot || k.mode != song.keyMode { keySuggestion = k }
    }

    func acceptKeySuggestion() {
        guard let k = keySuggestion else { return }
        song.keyRoot = k.root; song.keyMode = k.mode
        keySuggestion = nil
        message = "키를 \(song.keyName)로 바꿨어요. 나란한조(같은 음을 쓰는 장조·단조)와 헷갈릴 수 있으니 들어 보고 정해 주세요."
    }

    // MARK: 박 위치

    func recalc() {
        let base = recOrigin ?? (hum.tA - Double(firstBeat - 1) * song.bt)
        let (o, s) = ChordFit.origin(hum: hum, song: song, base: base, offsetMs: offsetMs, auto: autoAlign)
        origin = o; shift = s
    }

    private func songChanged(from old: Song) {
        if firstBeat > song.bpb { firstBeat = 1 }
        let structural = old.keyMode != song.keyMode || old.style != song.style || old.interval != song.interval
            || old.bpb != song.bpb || old.bars != song.bars
        if let p = lastPreset, structural {
            if let b = song.build(p, ivB: song.ivBeats()) { timeline = b } else { lastPreset = nil; fix() }
        } else if old.style != song.style {
            timeline = timeline.map { var c = $0; c.q = song.styled(c.s, c.q); return c }
        }
        if old.bpm != song.bpm || old.bpb != song.bpb || old.feel != song.feel { recalc() }
        let d = UserDefaults.standard
        d.set(song.keyRoot, forKey: "hs.keyRoot"); d.set(song.keyMode, forKey: "hs.keyMode")
        d.set(song.style, forKey: "hs.style"); d.set(song.interval, forKey: "hs.interval")
    }

    static func savedSong(bpm: Int, bpb: Int, bars: Int) -> Song {
        let d = UserDefaults.standard
        var s = Song()
        if d.object(forKey: "hs.keyRoot") != nil { s.keyRoot = d.integer(forKey: "hs.keyRoot"); s.keyMode = d.integer(forKey: "hs.keyMode") }
        s.style = d.integer(forKey: "hs.style")
        s.interval = d.string(forKey: "hs.interval") ?? "auto"
        s.bpm = bpm; s.bpb = bpb; s.bars = bars
        return s
    }

    // MARK: 추정

    func estimateKey() {
        let k = hum.guessKey()
        song.keyRoot = k.root; song.keyMode = k.mode
        keySuggestion = nil
        message = "키를 \(song.keyName)로 추정했어요. 나란한조(같은 음을 쓰는 장조·단조)와 헷갈릴 수 있어요."
    }

    func estimateTempo() {
        let g = hum.guessGrid()
        song.bpm = g.bpm; song.feel = g.feel
        message = "템포를 \(g.bpm)로 추정했어요. 두 배나 절반으로 잡히면 직접 고쳐 주세요."
    }

    // MARK: 진행

    func usePreset(_ p: Preset) {
        lastPreset = p
        if let b = p.bars { song.bars = b }
        timeline = song.build(p, ivB: song.ivBeats()) ?? []
    }

    struct PresetRow: Identifiable { let p: Preset; let chords: [Chord]; let fit: Double?; var id: String { p.id } }

    func presetRows() -> [PresetRow] {
        let f = fit, iv = song.ivBeats()
        return Presets.all.filter { genre == "all" || $0.g == genre }
            .compactMap { p in song.build(p, ivB: iv).map { PresetRow(p: p, chords: $0, fit: f.avgFit($0)) } }
            .enumerated().sorted { ($0.element.fit ?? -1, -$0.offset) > ($1.element.fit ?? -1, -$1.offset) }.map(\.element)
    }

    // MARK: 타임라인 편집 (직접 고치면 프리셋 연결을 끊는다)

    func fix() {
        timeline = timeline.map { var c = $0; c.start = max(0, (c.start * 2).rounded() / 2); c.len = max(0.5, (c.len * 2).rounded() / 2); return c }
            .enumerated().sorted { ($0.element.start, $0.offset) < ($1.element.start, $1.offset) }.map(\.element)
    }
    private func edited() { lastPreset = nil; fix() }

    func index(of id: UUID) -> Int? { timeline.firstIndex { $0.id == id } }

    func setChord(_ id: UUID, s: Int, q: String) { guard let i = index(of: id) else { return }; timeline[i].s = s; timeline[i].q = q; edited() }
    func setStart(_ id: UUID, _ v: Double) { guard let i = index(of: id) else { return }; timeline[i].start = max(0, v); edited() }
    func setLen(_ id: UUID, _ v: Double) { guard let i = index(of: id) else { return }; timeline[i].len = max(0.5, v); edited() }
    func delete(_ id: UUID) { guard let i = index(of: id) else { return }; timeline.remove(at: i); edited() }
    func split(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let c = timeline[i]; guard c.len >= 1 else { return }
        let h = (c.len / 2 * 2).rounded() / 2
        let half = h == 0 ? 0.5 : h
        timeline.insert(Chord(s: c.s, q: c.q, start: c.start + half, len: c.len - half), at: i + 1)
        timeline[i].len = half
        edited()
    }
    func add() {
        let end = timeline.reduce(0) { max($0, $1.start + $1.len) }, total = song.totalBeats
        let start = min(end, max(0, total - 0.5))
        timeline.append(Chord(s: 0, q: song.styled(0, song.keyMode == 1 ? "m" : ""), start: start, len: max(0.5, min(song.ivBeats(), total - start))))
        edited()
    }
    /// 간격 일괄 적용: 지금 코드 순서를 유지한 채 모든 코드를 같은 길이로.
    func respace(bars b: Double) {
        let len = b * Double(song.bpb), seq = timeline.map { ($0.s, $0.q) }
        guard !seq.isEmpty else { return }
        let total = song.totalBeats
        var out: [Chord] = [], t = 0.0, i = 0
        while t < total - 1e-6 { let (s, q) = seq[i % seq.count], l = min(len, total - t); out.append(Chord(s: s, q: q, start: t, len: l)); t += l; i += 1 }
        timeline = out; lastPreset = nil
    }

    var warnings: [String] {
        var w: [String] = [], end = 0.0
        for (i, c) in timeline.enumerated() {
            if c.start < end - 1e-6 { w.append("\(i + 1)번 코드가 앞 코드와 겹쳐요.") }
            if c.start > end + 1e-6 && i > 0 { w.append("\(i)번과 \(i + 1)번 코드 사이에 빈 구간이 있어요.") }
            end = max(end, c.start + c.len)
        }
        if end > song.totalBeats + 1e-6 { w.append("마지막 코드가 전체 마디 수를 넘어가요.") }
        return w
    }

    /// 코드를 직접 고를 때의 후보: 조 안팎 어휘를 지금 코드 종류 설정에 맞춰.
    func chordOptions(including c: Chord) -> [(s: Int, q: String)] {
        var list = song.vocab(extra: true).map { (s: $0.0, q: song.styled($0.0, $0.1)) }
        if !list.contains(where: { $0.s == c.s && $0.q == c.q }) { list.append((c.s, c.q)) }
        return list
    }
}
