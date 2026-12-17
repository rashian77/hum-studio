import Foundation

/// 탭 템포: 탭 시각(초, 단조 시계)을 모아 BPM을 낸다.
/// 마지막 탭에서 2초가 지나면 새로 시작하고, 최근 간격 최대 8개의 중앙값으로 계산해 튀는 탭 하나는 무시한다.
struct TapTempo {
    static let resetGap = 2.0
    static let maxIntervals = 8
    static let range = 40...220

    private(set) var taps: [Double] = []

    /// 탭을 더하고, 탭이 2번 이상이면 BPM을 돌려준다.
    mutating func tap(at t: Double) -> Int? {
        if let last = taps.last, t - last > Self.resetGap || t <= last { taps = [] }
        taps.append(t)
        if taps.count > Self.maxIntervals + 1 { taps.removeFirst(taps.count - Self.maxIntervals - 1) }
        return Self.bpm(taps: taps)
    }

    mutating func reset() { taps = [] }

    static func bpm(taps: [Double]) -> Int? {
        guard taps.count >= 2 else { return nil }
        let iv = zip(taps.dropFirst(), taps).map { $0 - $1 }.suffix(maxIntervals)
        let m = RecordingMath.median(Array(iv))
        guard m > 0 else { return nil }
        return min(range.upperBound, max(range.lowerBound, Int((60 / m).rounded())))
    }
}
