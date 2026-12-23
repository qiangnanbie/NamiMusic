import SwiftUI
#if os(iOS)
import AVKit
#endif

struct PlayerView: View {
    @EnvironmentObject private var store: MusicStore
    let track: Track
    @ObservedObject var engine: AudioEngine
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrub: Double?

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 700 || geo.size.width > geo.size.height
            let short = geo.size.height < 490
            let padding: CGFloat = wide ? (short ? 22 : 42) : 28
            VStack(spacing: short ? 0 : 10) {
                header
                if wide {
                    horizontal(size: geo.size, short: short)
                } else {
                    portrait(size: geo.size)
                }
            }
            .padding(.horizontal, padding)
            .padding(.vertical, short ? 0 : 8)
            .frame(maxWidth: 1230, maxHeight: .infinity)
            .frame(maxWidth: .infinity)
        }
        .background {
            AlbumBackground(track: track, playing: engine.isPlaying)
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
        .tint(.white)
        .onChange(of: track.id) { _, _ in scrub = nil }
    }

    private var header: some View {
        HStack {
            TransportButton(name: "收起播放器", symbol: "chevron.down", size: 19) { store.expanded = false }
            Spacer()
            VStack(spacing: 2) {
                Text("正在播放").font(.caption.weight(.medium)).opacity(0.68)
                Text(track.album).font(.subheadline.bold()).lineLimit(1)
            }
            Spacer()
            TrackMenu(song: track)
        }.contentShape(Rectangle())
            .gesture(DragGesture().onEnded { drag in if drag.translation.height > 35 { store.expanded = false } })
    }

    private func portrait(size: CGSize) -> some View {
        let height = size.height
        let space: CGFloat = height > 740 ? 18 : 9
        let side = max(96, min(size.width - 56, height - (height > 740 ? 397 : 348), 490))
        return VStack(spacing: space) {
            Group {
                if store.showLyrics {
                    LyricPage(engine: engine)
                } else {
                    cover(side: side)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            info
            seek
            transport
            if height >= 630 { volume }
            actions(lyrics: true)
        }.frame(maxWidth: 530)
    }

    private func horizontal(size: CGSize, short: Bool) -> some View {
        let slim = size.height < 610
        let side = max(90, min(size.width * 0.40, size.height - (slim ? 72 : 390), 470))
        return HStack(spacing: short ? 22 : 44) {
            if slim {
                Group {
                    if store.showLyrics { LyricPage(engine: engine) }
                    else { cover(side: side) }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    info
                    Spacer(minLength: 0)
                    seek
                    transport
                    if size.height > 395 { volume }
                    actions(lyrics: true)
                    Spacer(minLength: 0)
                }.frame(maxWidth: .infinity)
            } else {
                VStack(spacing: 13) {
                    Spacer(minLength: 0)
                    cover(side: side)
                    Spacer(minLength: 0)
                    info
                    seek
                    transport
                    volume
                    actions(lyrics: false)
                }.frame(maxWidth: 460)
                LyricPage(engine: engine).frame(maxWidth: .infinity)
            }
        }.padding(.bottom, short ? 0 : 12)
    }

    private func cover(side: CGFloat) -> some View {
        Artwork(track: track, radius: 21)
            .frame(width: side, height: side)
            .overlay(RoundedRectangle(cornerRadius: 21).strokeBorder(.white.opacity(0.14), lineWidth: 0.7))
            .shadow(color: .black.opacity(0.32), radius: 22, y: 15)
            .scaleEffect(engine.isPlaying ? 1 : 0.91)
            .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: engine.isPlaying)
            .id(track.id)
            .gesture(DragGesture(minimumDistance: 26).onEnded { drag in
                let d = drag.translation
                if d.height > 55 && d.height > abs(d.width) { store.expanded = false }
                else if abs(d.width) > 48 { store.skip(d.width < 0 ? 1 : -1) }
            })
    }

    private var info: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title).font(.title2.bold())
                Text(track.artist).font(.title3).opacity(0.70)
            }.lineLimit(1)
            Spacer(minLength: 0)
            LikeButton(song: track)
            RoundButton(name: "添加到歌单", symbol: "plus") { store.panel = .save(track) }
        }
    }

    private var seek: some View {
        let duration = max(0.01, engine.duration)
        let time = min(duration, scrub ?? engine.elapsed)
        return VStack(spacing: 1) {
            Slider(value: Binding(get: { time }, set: { scrub = $0 }), in: 0...duration) { dragging in
                if !dragging, let scrub {
                    if let b = store.pointB, scrub >= b { store.resetLoop() }
                    engine.seek(to: scrub)
                    self.scrub = nil
                    store.save()
                }
            }.accessibilityLabel("播放进度")
            HStack {
                Text(clockText(time))
                Spacer()
                if let a = store.pointA {
                    Text("A \(clockText(a))  •  B \(store.pointB.map(clockText) ?? "…")")
                } else {
                    Text(URL(fileURLWithPath: track.audio).pathExtension.uppercased()).tracking(1)
                }
                Spacer()
                Text("−" + clockText(duration - time))
            }.font(.caption.monospacedDigit()).opacity(0.75)
        }
    }

    private var transport: some View {
        HStack(spacing: 0) {
            TransportButton(name: "随机播放", symbol: "shuffle", size: 17, on: store.state.queue.shuffled) {
                store.shuffle()
            }
            Spacer(minLength: 0)
            TransportButton(name: "上一首", symbol: "backward.fill", size: 28) { store.skip(-1) }
            Spacer(minLength: 0)
            PlayButton(engine: engine, size: 42)
            Spacer(minLength: 0)
            TransportButton(name: "下一首", symbol: "forward.fill", size: 28) { store.skip(1) }
            Spacer(minLength: 0)
            TransportButton(name: store.state.queue.mode.rawValue,
                            symbol: store.state.queue.mode == .one ? "repeat.1" : "repeat",
                            size: 17, on: store.state.queue.mode != .off) { store.repeatMode() }
        }.frame(minHeight: 58)
    }

    private var volume: some View {
        HStack(spacing: 12) {
            Image(systemName: "speaker.fill")
            Slider(value: $engine.volume, in: 0...1).accessibilityLabel("播放器音量")
            Image(systemName: "speaker.wave.3.fill")
        }.font(.caption).opacity(0.8)
    }

    private func actions(lyrics: Bool) -> some View {
        HStack(spacing: 0) {
            if lyrics {
                TransportButton(name: "歌词", symbol: "quote.bubble", size: 19, on: store.showLyrics) {
                    withAnimation(.easeInOut(duration: 0.25)) { store.showLyrics.toggle() }
                }
                Spacer(minLength: 0)
            }
            TransportButton(name: "音效与变速", symbol: "slider.vertical.3", size: 19,
                            on: engine.gains.contains { $0 != 0 } || engine.rate != 1) { store.panel = .equalizer }
            #if os(iOS)
            Spacer(minLength: 0)
            OutputPicker().frame(width: 42, height: 44)
            #endif
            Spacer(minLength: 0)
            TransportButton(name: "睡眠定时", symbol: "moon", size: 19,
                            on: store.sleepUntil != nil || store.stopAfterTrack) { store.panel = .timer }
            Spacer(minLength: 0)
            TransportButton(name: "播放队列", symbol: "list.bullet", size: 20) { store.panel = .queue }
        }.padding(.horizontal, 6)
    }
}

private struct AlbumBackground: View {
    let track: Track
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var moved = false

    var body: some View {
        ZStack {
            Color.black
            Artwork(track: track, radius: 0)
                .saturation(1.55)
                .blur(radius: 64, opaque: true)
                .scaleEffect(1.55)
                .rotationEffect(.degrees(moved && playing && !reduceMotion ? 14 : -12))
                .animation(.easeInOut(duration: 14).repeatForever(autoreverses: true), value: moved)
                .id(track.id)
            LinearGradient(colors: [.black.opacity(0.25), .black.opacity(0.64)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
        .onAppear { moved = true }
        .animation(.easeInOut(duration: 0.7), value: track.id)
    }
}

private struct LyricPage: View {
    @EnvironmentObject private var store: MusicStore
    @ObservedObject var engine: AudioEngine
    @State private var askOnline = false
    private var active: Int? { store.lyrics.active(at: engine.elapsed) }

    var body: some View {
        if store.lyrics.lines.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "quote.bubble").font(.largeTitle)
                Text("暂无歌词").font(.title2.bold())
                if store.fetchingLyrics { ProgressView() }
                else {
                    Button("在线匹配歌词") { askOnline = true }.buttonStyle(.bordered)
                    Text("也可以从音乐库导入同名 LRC 文件").font(.caption).opacity(0.64)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
                .confirmationDialog("将曲名、艺人、专辑和时长发给 LRCLIB 匹配歌词？",
                                    isPresented: $askOnline, titleVisibility: .visible) {
                    Button("匹配歌词") { Task { await store.matchLyrics() } }
                    Button("取消", role: .cancel) {}
                }
        } else {
            GeometryReader { geo in
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            ForEach(store.lyrics.lines.indices, id: \.self) { i in
                                let line = store.lyrics.lines[i]
                                let highlight = !store.lyrics.synced || i == active
                                let prefix = highlight ? line.highlighted(at: engine.elapsed) : ""
                                Button {
                                    guard store.lyrics.synced else { return }
                                    store.resetLoop()
                                    engine.seek(to: line.start)
                                    if !engine.isPlaying { store.toggle() }
                                } label: {
                                    (Text(prefix).foregroundColor(.white)
                                     + Text(String(line.text.dropFirst(prefix.count)))
                                        .foregroundColor(.white.opacity(highlight && line.words.isEmpty ? 1 : 0.43)))
                                        .font(.system(size: geo.size.width > 380 ? 30 : 24, weight: .bold))
                                        .multilineTextAlignment(.leading)
                                        .lineSpacing(4).fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .shadow(color: .white.opacity(highlight ? 0.20 : 0), radius: 7)
                                }.buttonStyle(.plain).id(i)
                            }
                        }
                        .padding(.vertical, store.lyrics.synced ? geo.size.height * 0.40 : 26)
                        .padding(.horizontal, 6)
                    }
                    .scrollIndicators(.hidden)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0),
                                                 .init(color: .black, location: 0.13),
                                                 .init(color: .black, location: 0.85),
                                                 .init(color: .clear, location: 1)],
                                         startPoint: .top, endPoint: .bottom))
                    .onChange(of: active, initial: true) { _, line in
                        withAnimation(.easeInOut(duration: 0.38)) { proxy.scrollTo(line ?? 0, anchor: .center) }
                    }
                }
            }.id(store.current?.id)
        }
    }
}

#if os(iOS)
private struct OutputPicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.tintColor = .white
        view.activeTintColor = .systemPink
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}
#endif
