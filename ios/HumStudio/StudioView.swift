import SwiftUI

struct FitBadge: View {
    let fit: Double
    var prefix = ""
    var body: some View {
        let lv = ChordFit.level(fit)
        Text("\(prefix)\(Int((fit * 100).rounded()))% · \(lv.text)")
            .font(.caption.weight(.semibold).monospacedDigit())
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(FitBadge.color(fit).opacity(0.18), in: Capsule())
            .foregroundStyle(FitBadge.color(fit))
    }
    static func color(_ f: Double) -> Color {
        switch ChordFit.level(f).key { case "good": .green; case "warn": .orange; default: .red }
    }
}

/// 녹음에 코드를 입히는 화면: 키, 박 위치, 장르별 진행, 타임라인, 대안, 반주 재생.
struct StudioView: View {
    @ObservedObject var m: StudioModel
    @StateObject private var player = ChordPlayer()
    @State private var withClick = false

    var body: some View {
        let fit = m.fit
        Form {
            Section {
                LabeledContent("소리", value: m.sourceName)
                LabeledContent("소리 구간", value: String(format: "약 %.1f초", m.hum.tE - m.hum.tA))
                if !m.message.isEmpty { Text(m.message).font(.footnote).foregroundStyle(.secondary) }
                playControls
            }

            Section {
                Text("키: \(m.song.keyName)").font(.title3.bold())
                if let k = m.keySuggestion {
                    let name = m.song.cname(s: (k.root - m.song.keyRoot + 12) % 12, q: k.mode == 1 ? "m" : "")
                    VStack(alignment: .leading, spacing: 6) {
                        Text("허밍으로 추정한 키는 \(name)\(k.mode == 1 ? " (단조)" : " (장조)")이에요. 바꿀까요?")
                        Text("나란한조(같은 음을 쓰는 장조·단조)와 헷갈릴 수 있어요.").font(.caption).foregroundStyle(.secondary)
                        HStack {
                            Button("바꾸기") { m.acceptKeySuggestion() }.buttonStyle(.borderedProminent)
                            Button("그대로 두기") { m.keySuggestion = nil }.buttonStyle(.bordered)
                        }
                        .font(.footnote)
                    }
                }
                Picker("키", selection: $m.song.keyRoot) {
                    ForEach(0..<12, id: \.self) { Text(m.song.nm($0)).tag($0) }
                }
                Picker("장조·단조", selection: $m.song.keyMode) {
                    Text("장조").tag(0); Text("단조").tag(1)
                }
                .pickerStyle(.segmented)
                Button("허밍으로 키 추정") { m.estimateKey() }
            } header: {
                Text("곡의 키")
            } footer: {
                Text("키를 바꾸면 타임라인의 코드도 같은 도수로 옮겨져요.")
            }

            Section("타임라인") {
                TimelineBar(m: m, fit: fit, player: player)
                    .frame(height: 44)
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))
                ForEach(m.warnings, id: \.self) { Text($0).font(.footnote).foregroundStyle(.orange) }
                ForEach(Array(m.timeline.enumerated()), id: \.element.id) { i, c in
                    NavigationLink {
                        ChordDetailView(m: m, id: c.id)
                    } label: {
                        ChordRow(m: m, fit: fit, index: i, chord: c)
                    }
                }
                HStack {
                    Text("간격 일괄").font(.footnote).foregroundStyle(.secondary)
                    Spacer()
                    Button("반 마디") { m.respace(bars: 0.5) }
                    Button("1마디") { m.respace(bars: 1) }
                    Button("2마디") { m.respace(bars: 2) }
                }
                .buttonStyle(.borderless).font(.footnote)
                Button("코드 추가", systemImage: "plus") { m.add() }
            }

            Section {
                VStack(alignment: .leading) {
                    Slider(value: $m.wmel, in: 0...1)
                    HStack {
                        Text("← 곡 습관과 진행 흐름")
                        Spacer()
                        Text("허밍과의 일치 →")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
                Toggle("조 밖 코드도 후보에 포함", isOn: $m.extra)
            } header: {
                Text("대안 추천 기준")
            } footer: {
                Text("코드를 누르면 대안과 그 이유를 볼 수 있어요.")
            }

            Section("장르별 진행") {
                Picker("장르", selection: $m.genre) {
                    ForEach(Presets.genres, id: \.id) { Text($0.name).tag($0.id) }
                }
                let rows = m.presetRows()
                if rows.isEmpty {
                    Text("이 장르는 \(m.song.keyMode == 1 ? "단조" : "장조") 키에 쓸 수 있는 진행이 없어요. 키를 바꿔 보세요.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(rows) { r in PresetRowView(m: m, row: r) }
            }

            Section("박자") {
                Stepper("템포 \(m.song.bpm) BPM", value: $m.song.bpm, in: 40...220)
                Picker("박자표", selection: $m.song.bpb) { Text("4/4").tag(4); Text("3/4").tag(3) }
                Picker("리듬 느낌", selection: $m.song.feel) { Text("직선 8분").tag(0); Text("셔플").tag(1) }
                Stepper("전체 \(m.song.bars)마디", value: $m.song.bars, in: 1...32)
                if !m.isRecording { Button("허밍으로 템포 추정") { m.estimateTempo() } }
            }

            Section {
                if m.isRecording {
                    Text("녹음의 카운트인으로 1마디 1박을 정했어요.").font(.footnote)
                } else {
                    Picker("첫 소리가", selection: $m.firstBeat) {
                        ForEach(1...m.song.bpb, id: \.self) { Text("\($0)박").tag($0) }
                    }
                }
                Stepper("미세 조정 \(Int(m.offsetMs))ms", value: $m.offsetMs, in: -500...500, step: 10)
                Toggle("박 위치 자동 맞춤", isOn: $m.autoAlign)
                if let s = m.shift { Text("박 위치를 \(Int((s * 1000).rounded()))ms 옮겨 맞췄어요.").font(.footnote).foregroundStyle(.secondary) }
                LabeledContent("1마디 1박", value: String(format: "%.3f초", m.origin))
            } header: {
                Text("박 위치")
            }

            Section {
                Picker("코드 종류", selection: $m.song.style) {
                    Text("장르 기본").tag(0); Text("3화음으로").tag(1); Text("7th로").tag(2)
                }
                Picker("코드 변경 간격", selection: $m.song.interval) {
                    Text("추천 (템포 기준)").tag("auto"); Text("반 마디").tag("h"); Text("1마디").tag("1"); Text("2마디").tag("2")
                }
            } footer: {
                let r = m.song.recommend()
                Text("1마디 = \(String(format: "%.1f", Double(m.song.bpb) * m.song.bt))초. 코드 한 개가 1~4초면 자연스럽게 들려서, 이 템포의 추천은 \(m.song.intervalLabel(r))(\(String(format: "%.1f", r * m.song.bt))초)예요.")
            }
        }
        .navigationTitle("코드 입히기")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { player.stop() }
    }

    @ViewBuilder private var playControls: some View {
        if player.playing {
            TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                Text(playLabel).font(.headline.monospacedDigit()).frame(maxWidth: .infinity)
            }
            Button("소리 멈추기", systemImage: "stop.fill", role: .destructive) { player.stop() }
        } else {
            Button("허밍과 함께 듣기", systemImage: "play.fill") { player.play(m, withHum: true, click: withClick) }
            Button("진행만 듣기", systemImage: "pianokeys") { player.play(m, withHum: false, click: withClick) }
            Toggle("메트로놈 클릭", isOn: $withClick)
        }
    }

    private var playLabel: String {
        guard let t = player.position() else { return "" }
        let pos = (t - m.origin) / m.song.bt
        if pos < 0 { return "카운트인" }
        let b = Int(pos)
        if Double(b) >= m.song.totalBeats { return "끝" }
        let cur = m.timeline.last { $0.start <= pos }
        return "\(b / m.song.bpb + 1)마디 \(b % m.song.bpb + 1)박" + (cur.map { "  ·  " + m.song.cname($0) } ?? "")
    }
}

private struct ChordRow: View {
    @ObservedObject var m: StudioModel
    let fit: ChordFit
    let index: Int
    let chord: Chord

    var body: some View {
        let r = fit.fit(chord)
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 20, alignment: .leading)
                Text(m.song.cname(chord)).font(.title3.bold())
                Text(m.song.roman(chord)).font(.footnote).foregroundStyle(.secondary)
                Spacer()
                if let r { FitBadge(fit: r.fit) } else { Text("소리 없음").font(.caption).foregroundStyle(.secondary) }
            }
            Text("\(m.song.posText(chord.start)) · \(fmtBeats(chord.len)) (\(String(format: "%.1f", chord.len * m.song.bt))초)")
                .font(.caption).foregroundStyle(.secondary)
            if let r, let top = r.miss.indices.max(by: { r.miss[$0] < r.miss[$1] }), r.miss[top] > 0.2 * r.den {
                Text("코드 밖에서 자주 나오는 음: \(m.song.nm(top))").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

func fmtBeats(_ b: Double) -> String { b == b.rounded() ? "\(Int(b))박" : String(format: "%.1f박", b) }

private struct PresetRowView: View {
    @ObservedObject var m: StudioModel
    let row: StudioModel.PresetRow

    var body: some View {
        var seen: [Chord] = []
        for c in row.chords where seen.last.map({ m.song.cname($0) != m.song.cname(c) }) ?? true { seen.append(c) }
        let shown = Array(seen.prefix(8))
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(row.p.name).font(.headline)
                Spacer()
                if let f = row.fit { FitBadge(fit: f) }
            }
            Text(shown.map { m.song.cname($0) }.joined(separator: "  ")).font(.body.monospaced())
            Text(shown.map { m.song.roman($0) }.joined(separator: " – ")).font(.caption).foregroundStyle(.secondary)
            Text("\(Presets.genreName(row.p.g)) · \(row.p.src)").font(.caption2).foregroundStyle(.secondary)
            Button("이 진행으로 시작") { m.usePreset(row.p) }
                .buttonStyle(.bordered).font(.footnote)
        }
        .padding(.vertical, 2)
    }
}

/// 마디 격자 위에 코드 블록. 아래 띠 색이 적합도. 재생 중에는 지금 위치를 세로선으로.
private struct TimelineBar: View {
    @ObservedObject var m: StudioModel
    let fit: ChordFit
    @ObservedObject var player: ChordPlayer

    var body: some View {
        GeometryReader { geo in
            let total = m.song.totalBeats, W = geo.size.width, u = W / total
            ZStack(alignment: .topLeading) {
                ForEach(0...Int(total), id: \.self) { b in
                    Rectangle().fill(Color.secondary.opacity(b % m.song.bpb == 0 ? 0.5 : 0.15))
                        .frame(width: 1, height: geo.size.height).offset(x: min(W - 1, Double(b) * u))
                }
                ForEach(m.timeline) { c in
                    let w = max(0, min(c.len, total - c.start)) * u
                    VStack(spacing: 0) {
                        Text(m.song.cname(c)).font(.caption2.bold()).lineLimit(1).minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        Rectangle().fill(fit.fit(c).map { FitBadge.color($0.fit) } ?? .clear).frame(height: 4)
                    }
                    .frame(width: max(0, w - 2), height: geo.size.height)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                    .offset(x: c.start * u + 1)
                }
                if player.playing {
                    TimelineView(.animation) { _ in
                        if let t = player.position() {
                            let x = (t - m.origin) / m.song.bt * u
                            if x >= 0 && x <= W { Rectangle().fill(Color.red).frame(width: 2, height: geo.size.height).offset(x: x) }
                        }
                    }
                }
            }
        }
    }
}

/// 코드 하나: 적합도, 대안과 이유, 직접 고르기, 위치와 길이, 나누기와 삭제.
struct ChordDetailView: View {
    @ObservedObject var m: StudioModel
    let id: UUID
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let i = m.index(of: id) {
            content(i)
        } else {
            Text("이 코드는 지워졌어요.").foregroundStyle(.secondary)
        }
    }

    private func content(_ i: Int) -> some View {
        let c = m.timeline[i], fit = m.fit, song = m.song
        let r = fit.fit(c)
        let top = r.flatMap { r in r.miss.indices.max(by: { r.miss[$0] < r.miss[$1] }).flatMap { r.miss[$0] > 0.2 * r.den ? $0 : nil } }
        let alts = fit.alts(m.timeline, i, wmel: m.wmel, extra: m.extra)
        let prev = i > 0 ? m.timeline[i - 1] : nil, next = i + 1 < m.timeline.count ? m.timeline[i + 1] : nil
        return Form {
            Section {
                HStack {
                    Text(song.cname(c)).font(.largeTitle.bold())
                    Text(song.roman(c)).foregroundStyle(.secondary)
                    Spacer()
                    if let r { FitBadge(fit: r.fit, prefix: "멜로디 적합 ") }
                }
                Text("\(song.posText(c.start))부터 \(fmtBeats(c.len))").font(.footnote).foregroundStyle(.secondary)
                if let top { Text("코드 밖에서 자주 나오는 음: \(song.nm(top))").font(.footnote) }
                if r == nil { Text("이 구간에는 허밍 소리가 없어서 점수를 낼 수 없어요.").font(.footnote).foregroundStyle(.secondary) }
            }

            Section {
                if alts.isEmpty {
                    Text(r.map { $0.fit >= 0.75 ? "이미 잘 맞아요. 더 잘 맞는 후보가 없어요." : "지금보다 3%p 넘게 잘 맞는 후보가 없어요." } ?? "점수가 없어 대안을 고를 수 없어요.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(Array(alts.enumerated()), id: \.offset) { _, a in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(song.cname(a.chord)).font(.title3.bold())
                            Text(song.roman(a.chord)).font(.footnote).foregroundStyle(.secondary)
                            Spacer()
                            FitBadge(fit: a.fit)
                        }
                        ForEach(reasons(a, current: r, top: top, prev: prev, next: next), id: \.self) {
                            Text("· " + $0).font(.caption).foregroundStyle(.secondary)
                        }
                        Button("이 코드로 바꾸기") { m.setChord(id, s: a.chord.s, q: a.chord.q) }
                            .buttonStyle(.bordered).font(.footnote)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text("대안")
            } footer: {
                Text("순서는 '대안 추천 기준' 슬라이더(지금 허밍 일치 \(Int((m.wmel * 100).rounded()))%)로 정해요.")
            }

            Section("직접 고르기") {
                Picker("코드", selection: Binding(get: { "\(c.s)|\(c.q)" }, set: { v in
                    let p = v.split(separator: "|", omittingEmptySubsequences: false)
                    m.setChord(id, s: Int(p[0]) ?? c.s, q: p.count > 1 ? String(p[1]) : "")
                })) {
                    ForEach(m.chordOptions(including: c).map { "\($0.s)|\($0.q)" }, id: \.self) { key in
                        let p = key.split(separator: "|", omittingEmptySubsequences: false)
                        let s = Int(p[0])!, q = p.count > 1 ? String(p[1]) : ""
                        Text("\(song.cname(s: s, q: q))  (\(song.roman(s: s, q: q)))").tag(key)
                    }
                }
                Stepper("시작 \(song.posText(c.start))", value: Binding(get: { c.start }, set: { m.setStart(id, $0) }), in: 0...max(0, song.totalBeats - 0.5), step: 0.5)
                Stepper("길이 \(fmtBeats(c.len))", value: Binding(get: { c.len }, set: { m.setLen(id, $0) }), in: 0.5...max(0.5, song.totalBeats), step: 0.5)
                Button("반으로 나누기") { m.split(id) }.disabled(c.len < 1)
                Button("이 코드 삭제", role: .destructive) { m.delete(id); dismiss() }
            }
        }
        .navigationTitle("\(i + 1)번 코드")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// 대안을 고른 이유를 말로: 멜로디 일치, 코드 밖 음을 품는지, 앞뒤 흐름.
    private func reasons(_ a: ChordFit.Alt, current: ChordFit.Result?, top: Int?, prev: Chord?, next: Chord?) -> [String] {
        let song = m.song
        var out: [String] = []
        if let cur = current {
            out.append("멜로디 일치 \(Int((a.fit * 100).rounded()))% (지금 코드 \(Int((cur.fit * 100).rounded()))%)")
        }
        if let top {
            let tones = Set(Theory.tones(a.chord.q).map { (song.keyRoot + a.chord.s + $0) % 12 })
            if tones.contains(top) { out.append("자주 나오는 \(song.nm(top)) 음이 이 코드에 들어 있어요") }
        }
        func flow(_ v: Double) -> String { v >= 2 ? "자연스러운 흐름" : v >= 1 ? "무난한 흐름" : "흔하지 않은 흐름" }
        if let prev { out.append("\(song.cname(prev)) → \(song.cname(a.chord)): \(flow(song.trans(prev, a.chord)))") }
        else { out.append("첫 코드로 \((Theory.START[song.ml(a.chord)] ?? 0.3) >= 1 ? "자주 쓰여요" : "흔하지는 않아요")") }
        if let next { out.append("\(song.cname(a.chord)) → \(song.cname(next)): \(flow(song.trans(a.chord, next)))") }
        return out
    }
}
