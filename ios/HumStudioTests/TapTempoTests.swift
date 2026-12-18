import Testing
@testable import HumStudio

struct TapTempoTests {
    func taps(bpm: Double, count: Int, from t0: Double = 10) -> [Double] {
        (0..<count).map { t0 + Double($0) * 60 / bpm }
    }

    @Test func steadyTapsGiveTempo() {
        var tt = TapTempo()
        var out: Int?
        for t in taps(bpm: 92, count: 8) { out = tt.tap(at: t) }
        #expect(out == 92)
    }

    @Test func oneTapNeedsAnother() {
        var tt = TapTempo()
        #expect(tt.tap(at: 1) == nil)
        #expect(tt.tap(at: 1.5) == 120)
    }

    @Test func outlierIgnoredByMedian() {
        var ts = taps(bpm: 100, count: 6)
        ts[3] += 0.15   // 한 번 늦게 친 탭: 간격 하나는 길고 하나는 짧아진다
        var tt = TapTempo()
        var out: Int?
        for t in ts { out = tt.tap(at: t) }
        #expect(out == 100)
    }

    @Test func gapOverTwoSecondsStartsOver() {
        var tt = TapTempo()
        for t in taps(bpm: 60, count: 4) { _ = tt.tap(at: t) }
        #expect(tt.tap(at: 13 + 2.5) == nil)
        #expect(tt.taps.count == 1)
        #expect(tt.tap(at: 15.5 + 0.5) == 120)
    }

    @Test func clampsToRange() {
        #expect(TapTempo.bpm(taps: [0, 0.1]) == 220)
        #expect(TapTempo.bpm(taps: [0, 1.9]) == 40)
    }

    @Test func usesOnlyRecentIntervals() {
        var tt = TapTempo()
        for t in taps(bpm: 80, count: 5, from: 0) { _ = tt.tap(at: t) }
        let last = tt.taps.last!
        var out: Int?
        for t in taps(bpm: 120, count: 10, from: last + 0.5).dropFirst(0) { out = tt.tap(at: t) }
        #expect(out == 120)
        #expect(tt.taps.count == 9)
    }
}
