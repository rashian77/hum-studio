import AVFoundation
import QuartzCore
import SwiftUI

struct ContentView: View {
    @StateObject private var rec = Recorder()
    @AppStorage("hs.bpm") private var bpm = 92
    @AppStorage("hs.bpb") private var bpb = 4
    @AppStorage("hs.bars") private var bars = 8
    @AppStorage("hs.keyRoot") private var keyRoot = 4
    @AppStorage("hs.keyMode") private var keyMode = 0
    @Environment(\.openURL) private var openURL
    @State private var studio: StudioModel?
    @State private var showStudio = false
    @State private var importing = false
    @State private var analyzing = false
    @State private var analyzeError = ""
    @State private var tapTempo = TapTempo()
    @State private var tapInfo = ""
    @State private var tapCount = 0

    private var busy: Bool { rec.mode != .idle }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    let names = Song(keyRoot: keyRoot, keyMode: keyMode)
                    Picker("키", selection: $keyRoot) {
                        ForEach(0..<12, id: \.self) { Text(names.nm($0)).tag($0) }
                    }
                    Picker("장조·단조", selection: $keyMode) {
                        Text("장조").tag(0); Text("단조").tag(1)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("곡의 키")
                } footer: {
                    Text("코드를 입힐 때 이 키로 시작해요. 모르겠으면 그대로 두고, 녹음 뒤 '허밍으로 키 추정'을 써 보세요.")
                }
                .disabled(busy)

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

                Section {
                    if let t = rec.lastTake {
                        Button("방금 녹음에 코드 입히기", systemImage: "music.note.list") { openTake(t) }
                            .disabled(busy || analyzing)
                    }
                    Button("오디오 파일 불러오기", systemImage: "folder") { importing = true }
                        .disabled(busy || analyzing)
                    if analyzing { ProgressView("소리를 분석하는 중…") }
                    if !analyzeError.isEmpty { Text(analyzeError).font(.footnote).foregroundStyle(.red) }
                    if let s = studio, !showStudio {
                        Button("이어서 보기: \(s.sourceName)", systemImage: "arrow.uturn.forward") { showStudio = true }
                    }
                } header: {
                    Text("코드 입히기")
                } footer: {
                    Text("허밍을 MIDI로 바꾸지 않고, 소리의 12음 분포와 박 위치를 직접 읽어 코드 후보마다 맞는 정도와 이유를 보여 줘요. 음성 메모 파일도 불러올 수 있어요.")
                }
            }
            .navigationTitle("허밍 코드 스튜디오")
            .navigationDestination(isPresented: $showStudio) {
                if let s = studio { StudioView(m: s) }
            }
            #if DEBUG
            // 개발용: 시뮬레이터에서 `-demoFile <경로>`로 실행하면 그 파일을 바로 연다.
            .task {
                if studio == nil, let p = UserDefaults.standard.string(forKey: "demoFile") {
                    let url = URL(fileURLWithPath: p)
                    analyze(name: url.lastPathComponent, recOrigin: nil) { try AudioLoader.load(url) }
                }
            }
            #endif
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
                if case .success(let url) = result { openFile(url) }
            }
            .task(id: tapCount) {
                // 2초 동안 탭이 없으면 안내를 지운다 (다음 탭은 새로 시작된다).
                try? await Task.sleep(for: .seconds(TapTempo.resetGap))
                if !Task.isCancelled { tapInfo = "" }
            }
        }
    }
}

extension ContentView {
    private func openTake(_ t: Recorder.Take) {
        // 녹음은 녹음한 레이트 그대로 분석한다 (웹앱도 녹음 버퍼를 그대로 쓴다).
        analyze(name: "녹음 " + t.url.deletingPathExtension().lastPathComponent, recOrigin: t.origin) {
            try AudioLoader.load(t.url, targetRate: nil)
        }
    }

    private func openFile(_ url: URL) {
        analyze(name: url.lastPathComponent, recOrigin: nil) {
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            return try AudioLoader.load(url)
        }
    }

    fileprivate func analyze(name: String, recOrigin: Double?, load: @escaping @Sendable () throws -> ([Float], Double)) {
        analyzing = true; analyzeError = ""
        let song = StudioModel.savedSong(bpm: bpm, bpb: bpb, bars: bars)
        Task {
            let result: Result<(HumFeatures, [Float], Double)?, Error> = await Task.detached {
                do {
                    let (x, sr) = try load()
                    return .success(HumFeatures.analyze(x, sampleRate: sr).map { ($0, x, sr) })
                } catch { return .failure(error) }
            }.value
            analyzing = false
            switch result {
            case .failure(let e):
                analyzeError = e.localizedDescription
            case .success(nil):
                analyzeError = "소리를 거의 못 찾았어요. 마이크 가까이에서 조금 더 크고 또렷하게 허밍해 주세요."
            case .success(let v?):
                let m = StudioModel(hum: v.0, samples: v.1, sampleRate: v.2, recOrigin: recOrigin, sourceName: name, song: song)
                m.message = recOrigin != nil
                    ? String(format: "녹음을 분석했어요. 소리 구간은 약 %.1f초입니다.", v.0.tE - v.0.tA)
                    : String(format: "분석했어요. 소리 구간은 약 %.1f초입니다. 첫 소리가 몇 박째인지 맞는지 확인해 주세요.", v.0.tE - v.0.tA)
                studio = m
                showStudio = true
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
