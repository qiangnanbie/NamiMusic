import SwiftUI

@MainActor
struct BrowseView: View {
    @EnvironmentObject private var store: MusicStore
    let wide: Bool
    @State private var query = ""
    @FocusState private var searching: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            if store.importing {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在添加到音乐库…").font(.subheadline)
                }
            }
            switch store.tab {
            case .home: home
            case .discover: discover
            case .library: library
            case .search: search
            case .stats: ListeningReport()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 6) {
            Text(store.tab.rawValue).font(.largeTitle.bold())
                .lineLimit(1).minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Menu {
                Button { store.pickingFiles = true } label: {
                    Label("导入音频或同名 LRC", systemImage: "folder")
                }
                Button { store.panel = .download } label: {
                    Label("从 HTTPS 链接下载", systemImage: "link")
                }
            } label: {
                Image(systemName: "plus").font(.headline)
                    .frame(width: 36, height: 36)
                    .background(Color.coral.opacity(0.12), in: Circle())
                    .frame(width: 42, height: 44)
            }
            #if os(macOS)
            .menuStyle(.borderlessButton)
            #endif
            .menuIndicator(.hidden).fixedSize().disabled(store.importing)
            .accessibilityLabel("添加音乐")
            RoundButton(name: "设置", symbol: "gearshape") { store.panel = .settings }
        }
    }

    @ViewBuilder private var home: some View {
        let demos = store.tracks.filter(\.isDemo)
        let featured = demos.isEmpty ? Array(store.tracks.prefix(6)) : demos
        if featured.isEmpty {
            importActions
        } else {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(featured) { song in
                        spotlight(song, in: featured)
                            .containerRelativeFrame(.horizontal) { width, _ in
                                if width >= 850 { return (width - 28) / 3 }
                                if width >= 535 { return (width - 14) / 2 }
                                return width * 0.94
                            }
                    }
                }.scrollTargetLayout()
            }
            .frame(height: 220)
            .scrollIndicators(.hidden).scrollTargetBehavior(.viewAligned)

            HStack(spacing: 12) {
                shortcut("我喜欢", icon: "heart.fill") {
                    show("我喜欢的音乐", store.favorites)
                }
                shortcut("随心漫游", icon: "shuffle") {
                    store.playAll(store.tracks, random: true)
                    store.expanded = true
                }
            }
            if !store.recent.isEmpty { shelf("最近播放", songs: store.recent) }
            let picks = Array(store.tracks.reversed().prefix(9))
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle("为你精选", songs: picks)
                SongList(songs: picks)
            }
            if demos.count == store.tracks.count {
                VStack(alignment: .leading, spacing: 12) {
                    Text("添加你的音乐").font(.title2.bold())
                    Text("可以同时选择歌曲和同名的 LRC 歌词文件。")
                        .font(.subheadline).foregroundStyle(.secondary)
                    importActions
                }
            }
        }
    }

    private func spotlight(_ song: Track, in songs: [Track]) -> some View {
        ZStack(alignment: .topTrailing) {
            Button {
                store.start(song, in: songs)
                store.showLyrics = false
                store.expanded = true
            } label: {
                Artwork(track: song, radius: 0)
                    .overlay {
                        LinearGradient(colors: [.black.opacity(0.24), .clear, .black.opacity(0.76)],
                                       startPoint: .top, endPoint: .bottom)
                    }
                    .overlay {
                        VStack(alignment: .leading) {
                            Label(song.isDemo ? "潮音原创" : "今日精选", systemImage: "waveform")
                                .font(.caption.bold()).tracking(1)
                            Spacer()
                            HStack(alignment: .bottom, spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(song.title).font(.title.bold())
                                    Text(song.artist).font(.subheadline.weight(.medium)).opacity(0.86)
                                }.lineLimit(1)
                                Spacer(minLength: 0)
                                Image(systemName: "play.fill").font(.title3)
                                    .foregroundStyle(Color.black)
                                    .frame(width: 46, height: 46).background(.white, in: Circle())
                            }
                        }.foregroundStyle(.white).padding(18)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 21, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("播放《\(song.title)》· \(song.artist)")
            LikeButton(song: song).environment(\.colorScheme, .dark)
                .background(.black.opacity(0.18), in: Circle()).padding(10)
        }.frame(height: 220)
    }

    private func show(_ title: String, _ songs: [Track]) {
        store.panel = .collection(title, songs.map(\.id))
    }

    private func shortcut(_ label: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(label, systemImage: icon)
                .font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(Color.coral).frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.coral.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func sectionTitle(_ label: String, songs: [Track]) -> some View {
        HStack {
            Text(label).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { show(label, songs) } label: {
                HStack(spacing: 3) {
                    Text("全部")
                    Image(systemName: "chevron.right").font(.caption.bold())
                }.font(.subheadline).foregroundStyle(Color.coral)
            }.buttonStyle(.plain).accessibilityLabel("查看全部\(label)")
        }
    }

    private func shelf(_ title: String, songs: [Track]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle(title, songs: songs)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(songs.prefix(18)) { song in
                        Button { store.start(song, in: songs) } label: {
                            tile(song, title: song.title, subtitle: song.artist)
                        }.buttonStyle(.plain)
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private func tile(_ song: Track, title: String, subtitle: String, round: Bool = false) -> some View {
        let side: CGFloat = wide ? 165 : 136
        return VStack(alignment: round ? .center : .leading, spacing: 4) {
            Artwork(track: song, radius: round ? 100 : 12)
                .frame(width: side, height: side).padding(.bottom, 4)
            Text(title).font(.subheadline.weight(.medium))
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }
        .lineLimit(1).frame(width: side, alignment: round ? .center : .leading)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var discover: some View {
        if store.tracks.isEmpty {
            importActions
        } else {
            groups("专辑", by: \.album)
            groups("艺人", by: \.artist, round: true)
            let withLyrics = store.tracks.filter { !$0.lyrics.isEmpty }
            if !withLyrics.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    sectionTitle("跟着歌词听", songs: withLyrics)
                    ForEach(withLyrics.prefix(8)) { track in
                        SongRow(song: track, list: withLyrics, choose: {
                            store.start(track, in: withLyrics)
                            store.showLyrics = true
                            store.expanded = true
                        })
                    }
                }
            }
        }
    }

    private func groups(_ title: String, by key: KeyPath<Track, String>, round: Bool = false) -> some View {
        let grouped = Dictionary(grouping: store.tracks, by: { $0[keyPath: key] })
        let names = grouped.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title2.bold())
            ScrollView(.horizontal) {
                LazyHStack(spacing: 14) {
                    ForEach(names, id: \.self) { name in
                        if let songs = grouped[name], let first = songs.first {
                            Button { show(name, songs) } label: {
                                tile(first, title: name, subtitle: "\(songs.count) 首歌曲", round: round)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.scrollIndicators(.hidden)
        }
    }

    private var importActions: some View {
        HStack(spacing: 12) {
            shortcut("导入文件", icon: "folder.badge.plus") { store.pickingFiles = true }
            shortcut("链接下载", icon: "arrow.down.circle") { store.panel = .download }
        }.disabled(store.importing)
    }

    @ViewBuilder private var library: some View {
        importActions
        VStack(spacing: 0) {
            libraryRow("我喜欢的音乐", "heart.fill", count: store.favorites.count) {
                show("我喜欢的音乐", store.favorites)
            }
            libraryRow("最近播放", "clock", count: store.recent.count) {
                show("最近播放", store.recent)
            }
            libraryRow("专辑与艺人", "square.stack.fill") { store.tab = .discover }
        }
        VStack(alignment: .leading, spacing: 5) {
            Text("我的歌单").font(.title2.bold())
            libraryRow("新建歌单", "plus.circle.fill") { store.panel = .create }
            playlistRows(store.state.lists)
        }
        let songs = Array(store.tracks.reversed())
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("所有歌曲").font(.title2.bold())
                PlayPair(songs: songs)
                SongList(songs: songs)
            }
        }
    }

    private func playlistRows(_ lists: [Playlist]) -> some View {
        ForEach(lists) { list in
            libraryRow(list.name, "music.note.list", count: list.ids.count) {
                store.panel = .playlist(list.id)
            }
        }
    }

    private func libraryRow(_ title: String, _ icon: String, count: Int? = nil,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.title3).foregroundStyle(Color.coral).frame(width: 28)
                Text(title).lineLimit(1)
                Spacer()
                if let count { Text("\(count)").foregroundStyle(.secondary).monospacedDigit() }
                Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }
            .frame(minHeight: 50).contentShape(Rectangle())
            .overlay(alignment: .bottom) { Divider().padding(.leading, 40) }
        }.buttonStyle(.plain)
    }

    @ViewBuilder private var search: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("歌曲、艺人、专辑或歌单", text: $query)
                .textFieldStyle(.plain).focused($searching)
                .submitLabel(.search).onSubmit { searching = false }
            if !query.isEmpty {
                Button { query = ""; searching = true } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }.buttonStyle(.plain).accessibilityLabel("清除搜索词")
            }
        }
        .padding(.horizontal, 14).frame(minHeight: 46)
        .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
        .onAppear { searching = true }
        let songs = term.isEmpty ? store.tracks : store.tracks.filter { $0.matches(term) }
        let lists = store.state.lists.filter { $0.name.localizedStandardContains(term) }
        if !term.isEmpty && !lists.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("歌单").font(.title2.bold())
                playlistRows(lists)
            }
        }
        if !songs.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(term.isEmpty ? "浏览音乐库" : "歌曲 · \(songs.count)").font(.title2.bold())
                SongList(songs: songs)
            }
        } else if term.isEmpty || lists.isEmpty {
            ContentUnavailableView(term.isEmpty ? "音乐库为空" : "没有找到匹配的内容",
                                   systemImage: "magnifyingglass")
            importActions
        }
    }
}

@MainActor
private struct ListeningReport: View {
    @EnvironmentObject private var store: MusicStore

    private struct Day: Identifiable {
        let id: Date
        let seconds: Int
    }

    private var week: [Day] {
        let today = Calendar.current.startOfDay(for: Date())
        return (-6...0).compactMap { offset in
            guard let date = Calendar.current.date(byAdding: .day, value: offset, to: today) else { return nil }
            return Day(id: date, seconds: store.state.listeningSeconds[store.state.dateKey(date), default: 0])
        }
    }

    var body: some View {
        let days = week
        let peak = max(1, days.map(\.seconds).max() ?? 0)
        let plays = store.state.plays
        let ranked = store.tracks.filter { plays[$0.id, default: 0] > 0 }.sorted {
            plays[$0.id, default: 0] > plays[$1.id, default: 0]
        }
        VStack(alignment: .leading, spacing: 20) {
            Text("近 7 天").font(.headline).foregroundStyle(.secondary)
            Text(duration(days.reduce(0) { $0 + $1.seconds })).font(.largeTitle.bold())
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days) { day in
                    VStack(spacing: 10) {
                        Capsule().fill(day.seconds > 0 ? Color.coral : Color.secondary.opacity(0.2))
                            .frame(width: 18, height: max(4, 110 * CGFloat(day.seconds) / CGFloat(peak)))
                        Text(day.id, format: .dateTime.day()).font(.caption)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(day.id.formatted(.dateTime.month().day()) + " " + duration(day.seconds))
                }
            }
            Divider()
            HStack {
                Text("累计播放 \(plays.values.reduce(0, +)) 次")
                Spacer()
                Text("喜欢 \(store.state.liked.count) 首")
            }.font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Color.coral.opacity(0.075), in: RoundedRectangle(cornerRadius: 24))

        if ranked.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("从第一首开始").font(.title2.bold())
                Text("播放后，这里会显示你最常听的歌曲。").foregroundStyle(.secondary)
                PlayPair(songs: store.tracks)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("最常听的歌曲").font(.title2.bold())
                ForEach(ranked.prefix(10)) { song in
                    SongRow(song: song, list: ranked, accessory: "\(plays[song.id, default: 0]) 次")
                }
            }
        }
    }

    private func duration(_ seconds: Int) -> String {
        if seconds < 60 { return "\(seconds) 秒" }
        if seconds < 3600 { return "\(seconds / 60) 分钟" }
        return "\(seconds / 3600) 小时 \((seconds / 60) % 60) 分钟"
    }
}
