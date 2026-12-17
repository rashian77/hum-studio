import AVFoundation
import QuartzCore
import SwiftUI

struct ContentView: View {
    @StateObject private var rec = Recorder()
    @AppStorage("hs.bpm") private var bpm = 92
    @AppStorage("hs.bpb") private var bpb = 4
    @AppStorage("hs.bars") private var bars = 8
    @Environment(\.openURL) private var openURL
    @State private var tapTempo = TapTempo()
    @State private var tapInfo = ""
    @State private var tapCount = 0

    private var busy: Bool { rec.mode != .idle }

    var body: some View {
        NavigationStack {
            Form {
                Section("박자") {
                    Stepper("템포 \(bpm) BPM", value: $bpm, in: 40...220)
                    HStack {
                        Button {
                            tapCount += 1
                            if let b = tapTempo.tap(at: CACurrentMediaTime()) {
                                bpm = b
                                tapInfo = "탭 \(tapTempo.taps.count)번 → \(b) BPM"
                            } else {
                                tapInfo = "한 번 더 박에 맞춰 눌러 주세요"
                            }
                        } label: {
                            Label("탭 템포", systemImage: "hand.tap")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
                        if !tapInfo.isEmpty {
                            Text(tapInfo)
                                .font(.footnote.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Picker("박자표", selection: $bpb) {
                        Text("4/4").tag(4)
                        Text("3/4").tag(3)
                    }
                    .pickerStyle(.segmented)
                    Stepper("녹음 길이 \(bars)마디", value: $bars, in: 1...32)
                }
                .disabled(busy)

                Section {
                    if rec.mode == .recording {
                        BeatView(clock: rec.beatClock)
                        Button("녹음 멈추기", role: .destructive) { rec.finishRecording() }
                    } else {
                        Button {
                            Task { await rec.record(bpm: bpm, bpb: bpb, bars: bars) }
                        } label: {
                            Label("카운트인 후 녹음", systemImage: "record.circle")
                        }
                        .disabled(busy)
                    }
                    Text(rec.status)
                        .font(.footnote)
                        .foregroundStyle(rec.isError ? Color.red : Color.secondary)
                    if rec.micDenied {
                        Button("설정 열기") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
                        }
                    }
                } header: {
                    Text("허밍 녹음")
                } footer: {
                    Text("녹음할 때는 이어폰을 끼세요. 스피커로 클릭이 나오면 마이크에 섞여요. 소리는 기기 밖으로 나가지 않아요.")
                }

                Section("녹음 지연 보정") {
                    HStack {
                        Text("지연 (ms)")
                        Spacer()
                        TextField("0", value: $rec.latencyMs, format: .number)
                            .keyboardType(.numbersAndPunctuation)
                            .multilineTextAlignment(.trailing)
                            .frame(maxWidth: 90)
                    }
                    Button("지연 측정 (손뼉 8번)") { Task { await rec.calibrate() } }
                        .disabled(busy)
                }

                if let t = rec.lastTake {
                    Section("마지막 녹음") {
                        LabeledContent("길이", value: String(format: "%.1f초", t.seconds))
                        LabeledContent("1마디 1박 위치", value: String(format: "%.3f초", t.origin))
                        ShareLink(item: t.url) {
                            Label("녹음 파일 저장", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
            .navigationTitle("허밍 코드 스튜디오")
            .task(id: tapCount) {
                // 2초 동안 탭이 없으면 안내를 지운다 (다음 탭은 새로 시작된다).
                try? await Task.sleep(for: .seconds(TapTempo.resetGap))
                if !Task.isCancelled { tapInfo = "" }
            }
        }
    }
}

/// 녹음 중 지금 몇 마디 몇 박인지 보여 준다.
private struct BeatView: View {
    let clock: (t1: Double, bt: Double, bpb: Int, total: Int)?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.05)) { _ in
            Text(label)
                .font(.title2.monospacedDigit().bold())
                .frame(maxWidth: .infinity)
        }
    }

    private var label: String {
        guard let c = clock else { return "" }
        let pos = (Recorder.nowHost() - c.t1) / c.bt
        if pos < 0 { return "카운트인 \(c.bpb + Int(floor(pos)) + 1)" }
        let b = min(Int(pos), c.total - 1)
        return "\(b / c.bpb + 1)마디 \(b % c.bpb + 1)박"
    }
}

#Preview {
    ContentView()
}
