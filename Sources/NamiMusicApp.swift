import SwiftUI
import UniformTypeIdentifiers

@main
@MainActor
struct NamiMusicApp: App {
    @StateObject private var store = MusicStore()
    @AppStorage("theme") private var theme = "跟随系统"

    var body: some Scene {
        #if os(macOS)
        Window("潮音", id: "nami") {
            root.frame(minWidth: 740, minHeight: 560)
        }
        .defaultSize(width: 1120, height: 760)
        .commands {
            CommandMenu("播放") {
                Button("播放或暂停") { store.toggle() }.keyboardShortcut(.space, modifiers: [])
                Button("上一首") { store.skip(-1) }.keyboardShortcut(.leftArrow, modifiers: .command)
                Button("下一首") { store.skip(1) }.keyboardShortcut(.rightArrow, modifiers: .command)
                Divider()
                Button("音效均衡器") { store.panel = .equalizer }.keyboardShortcut("e")
                Button("导入音乐") { store.pickingFiles = true }.keyboardShortcut("o")
            }
        }
        #else
        WindowGroup { root }
        #endif
    }

    private var root: some View {
        MainView()
            .environmentObject(store)
            .preferredColorScheme(theme == "跟随系统" ? nil : (theme == "深色" ? .dark : .light))
            .tint(.coral)
    }
}

private struct ScrollFrame: PreferenceKey {
    static let defaultValue = CGRect.zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

private struct MainView: View {
    @EnvironmentObject private var store: MusicStore
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var motion = BarMotion()

    private var wideMinimum: CGFloat {
        #if os(macOS)
        0
        #else
        760
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= wideMinimum
            ZStack {
                Color.paper.ignoresSafeArea()
                HStack(spacing: 0) {
                    if wide { sidebar; Divider() }
                    content(wide: wide)
                }
                .allowsHitTesting(!store.expanded)
                .accessibilityHidden(store.expanded)
                if store.expanded, let track = store.current {
                    PlayerView(track: track, engine: store.engine)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .zIndex(1)
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.36), value: store.expanded)
        }
        .overlay(alignment: .top) { if store.panel == nil { Notice() } }
        .sheet(isPresented: Binding(get: { store.panel != nil }, set: { if !$0 { store.panel = nil } })) {
            Panels()
                .environmentObject(store)
                #if os(macOS)
                .frame(width: 510, height: 550)
                #else
                .presentationDragIndicator(.visible)
                #endif
        }
        .fileImporter(isPresented: $store.pickingFiles, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): Task { await store.importMusic(urls) }
            case .failure(let error): store.toast(error.localizedDescription)
            }
        }
        .confirmationDialog("从音乐库移除歌曲？", isPresented: Binding(
            get: { store.pendingRemoval != nil }, set: { if !$0 { store.pendingRemoval = nil } }
        ), titleVisibility: .visible, presenting: store.pendingRemoval) { song in
            Button("移除《\(song.title)》", role: .destructive) { store.delete(song) }
            Button("取消", role: .cancel) {}
        } message: { _ in Text("只会移除潮音保存的副本，原文件保留。") }
        .onChange(of: phase) { _, phase in if phase != .active { store.save() } }
        .onChange(of: store.tab) { _, _ in motion = BarMotion() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label("潮音", systemImage: "waveform").font(.title.bold())
                .foregroundStyle(Color.coral).padding(.leading, 10).padding(.vertical, 22)
            ForEach(SectionTab.allCases) { tab in
                Button { store.tab = tab } label: {
                    HStack(spacing: 13) {
                        Image(systemName: tab.symbol).foregroundStyle(Color.coral).frame(width: 22)
                        Text(tab.rawValue)
                        Spacer()
                    }
                    .font(.body.weight(tab == store.tab ? .semibold : .regular))
                    .padding(12)
                    .background(Color.coral.opacity(tab == store.tab ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 12))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            Divider().padding(.vertical, 10)
            Button { store.panel = .collection("我喜欢的音乐", store.favorites.map(\.id)) } label: {
                Label("我喜欢的音乐", systemImage: "heart.fill")
            }.buttonStyle(.plain).padding(10)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(store.state.lists) { item in
                        Button { store.panel = .playlist(item.id) } label: {
                            Label(item.name, systemImage: "music.note.list").lineLimit(1)
                        }.buttonStyle(.plain)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(10)
            }
            Button { store.panel = .settings } label: {
                Label("设置", systemImage: "gearshape")
            }.buttonStyle(.plain).padding(12)
        }
        .padding(.horizontal, 14).padding(.bottom, 12).frame(width: 198)
        .background(.thinMaterial)
    }

    private func content(wide: Bool) -> some View {
        GeometryReader { geo in
            let compact = motion.compact && !wide
            ZStack(alignment: .bottom) {
                ScrollView {
                    BrowseView(wide: wide)
                        .padding(.horizontal, wide ? 32 : 20)
                        .padding(.top, 18)
                        .frame(maxWidth: 1180)
                        .frame(maxWidth: .infinity)
                        .padding(.bottom, wide ? 112 : 176)
                        .background(GeometryReader { inner in
                            Color.clear.preference(key: ScrollFrame.self, value: inner.frame(in: .named("browse")))
                        })
                }
                .id(store.tab)
                #if os(iOS)
                .scrollDismissesKeyboard(.interactively)
                #endif
                .coordinateSpace(name: "browse")
                .onPreferenceChange(ScrollFrame.self) { frame in
                    guard !wide, !store.expanded, frame.height > 0 else { return }
                    motion.update(offset: Double(-frame.minY), limit: Double(frame.height - geo.size.height))
                }
                BottomBar(wide: wide, compact: compact) { motion = BarMotion() }
                    .padding(.horizontal, wide ? 24 : 14)
                    .padding(.bottom, wide ? 18 : 6)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.32), value: compact)
            }
        }
    }
}
