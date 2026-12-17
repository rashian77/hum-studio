import Foundation
import Testing
@testable import HumStudio

/// 웹앱과 같은 합성 허밍(tests/make_hum.py가 만드는 tests/hum.wav)으로 분석 결과를 비교한다.
/// hum.wav는 저장소에 올리지 않는다(.gitignore). 없으면 이 시험들은 건너뛴다:
///   cd tests && python3 make_hum.py
/// 아래 JS 값은 같은 hum.wav를 Chrome에서 index.html로 분석한 값(node 비교 스크립트)이다.
/// make_hum.py는 매번 작은 잡음을 새로 넣으므로 파일을 다시 만들면 값이 조금 달라질 수 있다.
struct ParityTests {
    static let wavURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("tests/hum.wav")
    static var hasWav: Bool { FileManager.default.fileExists(atPath: wavURL.path) }

    static let jsCorrect = [84.11, 86.75, 89.37, 86.36]   // E C#m A B
    static let jsWrong = [29.59, 4.27, 27.29, 5.77]       // A B E C#m
    static let jsPresets: [String: Double] = [
        "pop1": 86.65, "pop2": 62.69, "pop3": 37.66, "jazz1": 33.59, "jazz2": 87.66, "blues": 52.19,
        "jpop": 22.23, "soul1": 31.06, "soul2": 53.79, "wan1": 47.66, "wan2": 60.91, "wan3": 71.46]

    func analyze() throws -> (HumFeatures, ChordFit, Song) {
        let (x, sr) = try AudioLoader.load(Self.wavURL)
        let hum = try #require(HumFeatures.analyze(x, sampleRate: sr))
        let song = Song()   // E 장조, 92, 4/4, 8마디 (웹앱 기본값)
        let (o, _) = ChordFit.origin(hum: hum, song: song, base: hum.tA, offsetMs: 0, auto: true)
        return (hum, ChordFit(hum: hum, song: song, origin: o), song)
    }

    @Test(.enabled(if: ParityTests.hasWav)) func baselineMatchesWebApp() throws {
        let (hum, fit, song) = try analyze()
        let tl = try #require(song.build(Presets.all[0], ivB: song.ivBeats()))
        let ok = tl.prefix(4).map { fit.fit($0)!.fit * 100 }
        let bad = [9, 11, 4, 1].enumerated().map { i, s in
            Chord(s: (s - song.keyRoot + 12) % 12, q: i == 3 ? "m" : "", start: Double(i * 4), len: 4)
        }.map { fit.fit($0)!.fit * 100 }
        print("프레임 \(hum.n), 시작점 \(hum.P.count), 첫 소리 \(hum.tA), 1박 \(fit.origin)")
        print("맞는 진행 Swift", ok.map { String(format: "%.2f", $0) }, "JS", Self.jsCorrect)
        print("틀린 진행 Swift", bad.map { String(format: "%.2f", $0) }, "JS", Self.jsWrong)
        #expect(tl.prefix(4).map(song.cname) == ["E", "C#m", "A", "B"])
        // CLAUDE.md 기준: 맞는 진행은 높고(84–89%), 틀린 진행은 낮다(4–31%)
        for v in ok { #expect(v > 80) }
        for v in bad { #expect(v < 32) }
        for (s, j) in zip(ok + bad, Self.jsCorrect + Self.jsWrong) { #expect(abs(s - j) < 1.5, "Swift \(s) vs JS \(j)") }
        #expect((347...348).contains(hum.n))   // 리샘플러 차이로 끝 프레임 하나가 다를 수 있다 (JS 348)
        #expect(abs(fit.origin - 0.83276) < 0.005)
    }

    @Test(.enabled(if: ParityTests.hasWav)) func presetsKeyAndTempoMatchWebApp() throws {
        let (hum, fit, song) = try analyze()
        for p in Presets.all {
            guard let ch = song.build(p, ivB: song.ivBeats()), let f = fit.avgFit(ch) else { continue }
            let js = try #require(Self.jsPresets[p.id])
            print("프리셋 \(p.id) Swift \(String(format: "%.2f", f * 100)) JS \(js)")
            #expect(abs(f * 100 - js) < 1.5, "\(p.id)")
        }
        let k = hum.guessKey(), g = hum.guessGrid()
        print("키 추정 \(k), 템포 추정 \(g)")
        #expect(k.root == 1 && k.mode == 1)   // JS도 C#m (E장조의 나란한조)으로 본다
        #expect(g.bpm == 92)
    }

    @Test(.enabled(if: ParityTests.hasWav)) func alternativesForWrongChords() throws {
        let (_, fit, song) = try analyze()
        let tl = [9, 11, 4, 1].enumerated().map { i, s in
            Chord(s: (s - song.keyRoot + 12) % 12, q: i == 3 ? "m" : "", start: Double(i * 4), len: 4)
        }
        // JS: A→E, B→C#m, E→A, C#m→B 가 첫 대안
        let first = (0..<4).map { fit.alts(tl, $0, wmel: 0.7, extra: false).first.map { song.cname($0.chord) } }
        print("첫 대안", first)
        #expect(first == ["E", "C#m", "A", "B"])
    }
}

struct TheoryTests {
    @Test func parseDegrees() {
        let s = Song()
        #expect(s.parseNum("ii7:1")! == (2, "m7", 1))
        #expect(s.parseNum("bVImaj7")! == (8, "maj7", 1))
        #expect(s.parseNum("I7:4")! == (0, "7", 4))
        #expect(s.parseNum("x") == nil)
        var m = Song(); m.keyMode = 1
        #expect(m.parseNum("iiø7:1")! == (2, "m7b5", 1))
    }

    @Test func recommendInterval() {
        var s = Song()
        #expect(s.recommend() == 4)       // 92 BPM 1마디 2.6초
        s.bpm = 200; #expect(s.recommend() == 4)   // 1마디 1.2초
        s.bpm = 50; #expect(s.recommend() == 2)
    }

    @Test func buildBluesFillsBars() {
        var s = Song(); s.bars = 12
        let tl = s.build(Presets.all.first { $0.id == "blues" }!, ivB: 4)!
        #expect(tl.reduce(0) { $0 + $1.len } == 48)
        #expect(tl.map(s.cname) == ["E7", "A7", "E7", "B7", "A7", "E7"])
        #expect(s.roman(tl[1]) == "IV7")
    }
}
