import SwiftUI

struct BottomBar: View {
    @EnvironmentObject private var store: MusicStore
    let wide: Bool
    let compact: Bool
    let expand: () -> Void
    @Namespace private var barSpace

    private var minimized: Bool { compact && store.current != nil }

    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                if minimized {
                    Button(action: expand) {
                        Image(systemName: store.tab.symbol).font(.title3.weight(.medium))
                            .foregroundStyle(Color.coral)
                            .frame(width: 56, height: 56)
                            .glassPill()
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("展开底栏 · \(store.tab.rawValue)")
                    .matchedGeometryEffect(id: "tabs", in: barSpace)
                }
                if let track = store.current {
                    MiniPlayer(track: track, engine: store.engine, wide: wide, compact: minimized)
                        .glassPill()
                        .matchedGeometryEffect(id: "mini", in: barSpace)
                }
            }
            if !wide && !minimized {
                HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        ForEach(SectionTab.allCases.filter { $0 != .search }) { tab in
                            tabButton(tab)
                        }
                    }
                    .padding(4).glassPill()
                    .matchedGeometryEffect(id: "tabs", in: barSpace)
                    Button { store.tab = .search } label: {
                        Image(systemName: "magnifyingglass").font(.system(size: 22, weight: .semibold))
                            .frame(width: 58, height: 58)
                            .foregroundStyle(store.tab == .search ? Color.coral : Color.primary)
                            .glassPill()
                    }.buttonStyle(.plain).accessibilityLabel("搜索")
                }.transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .frame(maxWidth: wide ? 790 : 540)
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, Color.paper.opacity(0.9)], startPoint: .top, endPoint: .bottom)
                .padding(.horizontal, -36).padding(.top, -25)
                .ignoresSafeArea(edges: .bottom).allowsHitTesting(false)
        }
    }

    private func tabButton(_ item: SectionTab) -> some View {
        let selected = store.tab == item
        return Button { store.tab = item } label: {
            VStack(spacing: 3) {
                Image(systemName: item.symbol).font(.system(size: 20, weight: .medium))
                Text(item.rawValue).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(selected ? Color.coral : Color.primary)
            .background {
                if selected {
                    Capsule().fill(.primary.opacity(0.07)).matchedGeometryEffect(id: "tab", in: barSpace)
                }
            }.contentShape(Capsule())
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private extension View {
    func glassPill() -> some View {
        self.background(.regularMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 0.6))
            .shadow(color: .black.opacity(0.13), radius: 14, y: 5)
    }
}

private struct MiniPlayer: View {
    @EnvironmentObject private var store: MusicStore
    @AppStorage("miniLyrics") private var showLyrics = true
    let track: Track
    @ObservedObject var engine: AudioEngine
    let wide: Bool
    let compact: Bool

    private var subtitle: String {
        if showLyrics, let i = store.lyrics.active(at: engine.elapsed) { return store.lyrics.lines[i].text }
        return track.artist
    }

    var body: some View {
        HStack(spacing: 1) {
            Button { store.expanded = true } label: {
                HStack(spacing: 11) {
                    Artwork(track: track, radius: 9).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(track.title).font(.subheadline.weight(.semibold))
                        Text(subtitle).font(.caption).foregroundStyle(.secondary)
                            .contentTransition(.opacity)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("打开正在播放")
            if wide {
                LikeButton(song: track)
                TransportButton(name: "上一首", symbol: "backward.fill") { store.skip(-1) }
            }
            PlayButton(engine: engine)
            if !compact || wide {
                TransportButton(name: "下一首", symbol: "forward.fill") { store.skip(1) }
            }
            if wide {
                TransportButton(name: "队列", symbol: "list.bullet") { store.panel = .queue }
            }
        }
        .padding(.leading, 10).padding(.trailing, 14)
        .frame(height: compact ? 56 : 62)
        .overlay(alignment: .bottom) {
            GeometryReader { proxy in
                Capsule().fill(Color.coral)
                    .frame(width: proxy.size.width * min(1, engine.elapsed / max(engine.duration, 0.1)), height: 2)
            }.frame(height: 2).padding(.horizontal, 28)
        }
        .contentShape(Capsule())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            if value.translation.height < -24 { store.expanded = true }
            else if abs(value.translation.width) > 44 { store.skip(value.translation.width < 0 ? 1 : -1) }
        })
    }
}
