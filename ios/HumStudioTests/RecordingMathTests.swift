import Testing
@testable import HumStudio

/// 웹 시험(test_rec.js)처럼 합성 손뼉으로 지연 측정을 확인한다.
struct RecordingMathTests {
    let sr = 48_000.0

    func claps(at times: [Double], length: Double) -> [Float] {
        var x = [Float](repeating: 0, count: Int(length * sr))
        var seed: UInt64 = 1
        for t in times {
            let s = Int(t * sr), n = Int(0.03 * sr)
            for i in 0..<n where s + i < x.count {
                seed = seed &* 6364136223846793005 &+ 1
                let r = Float(Double(seed >> 33) / Double(1 << 31)) * 2 - 1
                x[s + i] = r * 0.5 * (1 - Float(i) / Float(n))
            }
        }
        return x
    }

    @Test func calibrationFindsDelay() throws {
        let clicks = (0..<10).map { 0.5 + Double($0) * 0.6 }
        let x = claps(at: clicks.dropFirst(2).map { $0 + 0.12 }, length: 7)
        let c = try #require(RecordingMath.calibrate(clicks: clicks, onsets: RecordingMath.onsets(x, sampleRate: sr)))
        #expect(c.ms == 120)
        #expect(c.claps == 8)
        #expect(!c.uneven)
    }

    @Test func tooFewClapsFails() {
        let clicks = (0..<10).map { 0.5 + Double($0) * 0.6 }
        let x = claps(at: [clicks[2] + 0.1, clicks[3] + 0.1], length: 7)
        #expect(RecordingMath.calibrate(clicks: clicks, onsets: RecordingMath.onsets(x, sampleRate: sr)) == nil)
    }

    @Test func silenceHasNoOnsets() {
        #expect(RecordingMath.onsets([Float](repeating: 0.001, count: 48_000), sampleRate: sr).isEmpty)
    }

    @Test func clickTrackPlacesClicks() {
        // 첫 클릭을 0초에 두면 앞 구간이 없어 시작점으로 잡히지 않으므로(웹도 같다) 0.1초부터 둔다.
        let x = RecordingMath.clickTrack(times: [0.1, 0.6, 1.1], accents: [true, false, false], sampleRate: sr)
        let on = RecordingMath.onsets(x, sampleRate: sr)
        #expect(on.count == 3)
        for (a, b) in zip(on, [0.1, 0.6, 1.1]) { #expect(abs(a - b) < 0.006) }
    }

    @Test func wavHeader() {
        let d = RecordingMath.wav([0, 1, -1, 0.5], sampleRate: 44_100)
        #expect(d.count == 44 + 8)
        #expect(String(decoding: d[0..<4], as: UTF8.self) == "RIFF")
        #expect(String(decoding: d[8..<12], as: UTF8.self) == "WAVE")
        let sr = d[24..<28].enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        #expect(sr == 44_100)
        let s1 = Int16(bitPattern: UInt16(d[46]) | UInt16(d[47]) << 8)
        #expect(s1 == 32767)
    }
}
