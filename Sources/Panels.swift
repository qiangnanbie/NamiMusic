import SwiftUI

struct Panels: View {
    @EnvironmentObject private var store: MusicStore
    @State private var confirmDelete = false
    @State private var input = ""

    private var title: String {
        switch store.panel {
        case .queue: "播放队列"
        case .equalizer: "音效与变速"
        case .settings: "设置"
        case .save: "添加到歌单"
        case .create: "新建歌单"
        case .timer: "睡眠定时"
        case .collection(let name, _): name
        case .playlist(let id): store.state.lists.first { $0.id == id }?.name ?? "歌单"
        case .download: "下载音乐"
        case nil: ""
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).font(.title2.bold()).lineLimit(1)
                Spacer()
                RoundButton(name: "完成", symbol: "xmark") { store.panel = nil }
            }.padding(.horizontal, 20).padding(.top, 18).padding(.bottom, 6)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch store.panel {
                    case .queue: queue
                    case .equalizer: Equalizer(engine: store.engine)
                    case .settings: Preferences()
                    case .save(let song): editLists(for: song)
                    case .create: create(song: nil)
                    case .timer: timer
                    case .collection(let title, let ids):
                        collection(title == "我喜欢的音乐" ? store.favorites : store.resolve(ids))
                    case .playlist(let id):
                        if let list = store.state.lists.first(where: { $0.id == id }) { playlist(list) }
                    case .download: download
                    case nil: EmptyView()
                    }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
            }.id(store.panel?.id)
        }
        .onChange(of: store.panel?.id) { _, _ in input = "" }
        .tint(.coral)
        .overlay(alignment: .bottom) { Notice() }
    }

    private var queue: some View {
        let items = store.queue
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("\(items.count) 首").font(.headline)
                Spacer()
                Button { store.shuffle() } label: {
                    Image(systemName: "shuffle").foregroundStyle(store.state.queue.shuffled ? Color.coral : Color.secondary)
                }.accessibilityLabel("随机播放")
                Button(store.state.queue.mode.rawValue) { store.repeatMode() }
            }.buttonStyle(.bordered)
            LazyVStack(spacing: 0) {
                ForEach(items) { song in
                    HStack(spacing: 5) {
                        SongRow(song: song, list: items, menu: false) { store.choose(song) }
                        Menu {
                            if song.id != store.current?.id {
                                Button("下一首播放") { store.enqueue(song) }
                            }
                            Button("上移") { store.move(song, by: -1) }.disabled(song.id == items.first?.id)
                            Button("下移") { store.move(song, by: 1) }.disabled(song.id == items.last?.id)
                            if song.id != store.current?.id {
                                Button("移出队列", role: .destructive) { store.dequeue(song) }
                            }
                        } label: {
                            Image(systemName: "line.3.horizontal").frame(width: 34, height: 44)
                        }.fixedSize().accessibilityLabel("编辑队列")
                    }
                }
            }
        }
    }

    @ViewBuilder private func collection(_ songs: [Track], list: UUID? = nil) -> some View {
        if songs.isEmpty {
            ContentUnavailableView("还没有歌曲", systemImage: "music.note.list",
                                   description: Text("在歌曲菜单中点喜欢或添加到歌单。"))
        } else {
            PlayPair(songs: songs)
            LazyVStack(spacing: 0) {
                ForEach(songs) { song in
                    HStack(spacing: 0) {
                        SongRow(song: song, list: songs, menu: false)
                        if let list {
                            TransportButton(name: "从歌单移除", symbol: "minus.circle", size: 19) {
                                store.toggleMembership(song, list: list)
                            }
                        } else { LikeButton(song: song) }
                    }
                }
            }
        }
    }

    @ViewBuilder private func playlist(_ list: Playlist) -> some View {
        collection(store.resolve(list.ids), list: list.id)
        Button("删除歌单", role: .destructive) { confirmDelete = true }
            .confirmationDialog("删除「\(list.name)」？歌曲仍会保留在音乐库。",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("删除歌单", role: .destructive) { store.deleteList(list.id) }
                Button("取消", role: .cancel) {}
            }
    }

    private func create(song: Track?) -> some View {
        HStack {
            TextField("输入歌单名称", text: $input).textFieldStyle(.roundedBorder)
                .onSubmit { store.create(input, with: song) }
            Button("创建") { store.create(input, with: song) }
                .buttonStyle(.borderedProminent)
                .disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    @ViewBuilder private func editLists(for song: Track) -> some View {
        SongRow(song: song, list: [song], menu: false)
        create(song: song)
        ForEach(store.state.lists) { list in
            Button { store.toggleMembership(song, list: list.id) } label: {
                HStack {
                    Image(systemName: "music.note.list")
                    Text(list.name)
                    Spacer()
                    Image(systemName: list.ids.contains(song.id) ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(Color.coral)
                }.frame(minHeight: 42).contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder private var download: some View {
        Text("输入你有权下载的 HTTPS 音频直链，下载完成后会保存在本机音乐库。")
            .font(.subheadline).foregroundStyle(.secondary)
        TextField("https://…/song.mp3", text: $input)
            .textFieldStyle(.roundedBorder).autocorrectionDisabled()
            #if os(iOS)
            .keyboardType(.URL).textInputAutocapitalization(.never)
            #endif
        Button(store.importing ? "下载中…" : "下载到音乐库") {
            let address = input
            store.panel = nil
            Task { await store.download(address) }
        }.buttonStyle(.borderedProminent).disabled(store.importing || input.isEmpty)
    }

    @ViewBuilder private var timer: some View {
        if let end = store.sleepUntil {
            HStack {
                Text("距离暂停")
                Spacer()
                Text(end, style: .timer).font(.title2.monospacedDigit()).foregroundStyle(Color.coral)
            }
        }
        ForEach([5, 10, 15, 30, 45, 60], id: \.self) { minutes in
            Button("\(minutes) 分钟后暂停") {
                store.resetTimer()
                store.sleepUntil = Date().addingTimeInterval(Double(minutes) * 60)
                store.panel = nil
                store.toast("将在 \(minutes) 分钟后暂停")
            }.buttonStyle(.plain).frame(minHeight: 30)
        }
        Button(store.stopAfterTrack ? "本首结束后暂停 ✓" : "本首结束后暂停") {
            store.resetTimer()
            store.resetLoop()
            store.stopAfterTrack = true
            store.panel = nil
            store.toast("本首结束后暂停")
        }.buttonStyle(.bordered)
        if store.sleepUntil != nil || store.stopAfterTrack {
            Button("关闭睡眠定时", role: .destructive) { store.resetTimer() }
        }
    }
}

private struct Equalizer: View {
    @EnvironmentObject private var store: MusicStore
    @ObservedObject var engine: AudioEngine
    private let presets = ["原声", "低音", "人声", "摇滚", "柔和"]
    private let curves: [[Double]] = [[0, 0, 0, 0, 0], [6, 3, 0, -1, 0], [-3, -1, 3, 4, 1],
                                      [4, 2, -2, 3, 5], [1, 2, 0, -2, -3]]
    private let bands = ["60 Hz", "250 Hz", "1 kHz", "4 kHz", "12 kHz"]

    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(presets.indices, id: \.self) { i in
                        Button(presets[i]) { engine.gains = curves[i] }
                            .buttonStyle(.bordered).tint(engine.gains == curves[i] ? Color.coral : Color.secondary)
                    }
                }
            }.scrollIndicators(.hidden)
            ForEach(bands.indices, id: \.self) { i in
                HStack {
                    Text(bands[i]).frame(width: 58, alignment: .leading)
                    Slider(value: Binding(get: { engine.gains[i] }, set: { engine.gains[i] = $0 }),
                           in: -12...12, step: 1).accessibilityLabel(bands[i])
                    Text(String(format: "%+.0f dB", engine.gains[i])).frame(width: 60, alignment: .trailing)
                }.font(.caption.monospacedDigit())
            }
            Divider()
            HStack {
                Text("播放速度").font(.headline)
                Spacer()
                Text(String(format: "%.2f×", engine.rate)).monospacedDigit()
            }
            Slider(value: $engine.rate, in: 0.5...2, step: 0.05).accessibilityLabel("播放速度")
            Button("恢复原声和正常速度") { engine.rate = 1; engine.gains = curves[0] }
            Divider()
            Text("A–B 片段循环").font(.headline)
            Text("播放到片段起点和终点时依次标记。切歌后清除标记。")
                .foregroundStyle(.secondary).font(.caption)
            HStack {
                Button(store.pointA.map { "A " + clockText($0) } ?? "标记 A") {
                    store.resetLoop()
                    store.pointA = engine.elapsed
                }.disabled(engine.duration < 1 || engine.elapsed > engine.duration - 1)
                Button(store.pointB.map { "B " + clockText($0) } ?? "标记 B") {
                    guard let a = store.pointA else { return }
                    store.stopAfterTrack = false
                    store.pointB = engine.elapsed
                    engine.seek(to: a)
                }.disabled(store.pointA == nil || engine.elapsed - (store.pointA ?? 0) < 0.5)
                Button("清除") { store.resetLoop() }.disabled(store.pointA == nil)
            }.buttonStyle(.bordered)
        }
    }
}

private struct Preferences: View {
    @EnvironmentObject private var store: MusicStore
    @AppStorage("theme") private var theme = "跟随系统"
    @AppStorage("miniLyrics") private var miniLyrics = true

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("外观").font(.headline)
            Picker("主题", selection: $theme) {
                ForEach(["跟随系统", "浅色", "深色"], id: \.self) { Text($0).tag($0) }
            }.pickerStyle(.segmented)
            Toggle("底栏同步歌词", isOn: $miniLyrics)
            Divider()
            Button { store.panel = .equalizer } label: { Label("音效均衡器与变速", systemImage: "slider.vertical.3") }
            Button { store.panel = .timer } label: { Label("睡眠定时", systemImage: "moon") }
            Button { store.panel = .download } label: { Label("从链接下载音乐", systemImage: "arrow.down.circle") }
            Divider()
            Label("潮音 1.0", systemImage: "waveform").font(.headline)
            Text("导入音频和歌词的副本保存在本机。只在你主动下载音频或匹配 LRCLIB 歌词时联网。")
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}
