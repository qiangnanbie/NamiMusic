import Foundation
import Combine

enum SectionTab: String, CaseIterable, Identifiable {
    case home = "推荐", discover = "探索", library = "音乐库", stats = "听歌报告", search = "搜索"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .home: "house.fill"
        case .discover: "safari.fill"
        case .library: "music.note.list"
        case .stats: "chart.bar.fill"
        case .search: "magnifyingglass"
        }
    }
}

enum Panel: Identifiable {
    case equalizer, queue, save(Track), create, timer, settings, download
    case collection(String, [String]), playlist(UUID)
    var id: String {
        switch self {
        case .equalizer: "eq"
        case .queue: "queue"
        case .save(let track): "save" + track.id
        case .create: "create"
        case .timer: "timer"
        case .settings: "settings"
        case .download: "download"
        case .collection(let title, _): title
        case .playlist(let id): id.uuidString
        }
    }
}

@MainActor
final class MusicStore: ObservableObject {
    let engine = AudioEngine()
    @Published private(set) var state = CollectionState()
    @Published private(set) var lyrics = Lyrics("")
    @Published var tab: SectionTab = .home
    @Published var expanded = false
    @Published var showLyrics = false
    @Published var panel: Panel?
    @Published var pickingFiles = false
    @Published var importing = false
    @Published var fetchingLyrics = false
    @Published var notice: String?
    @Published var pendingRemoval: Track?
    @Published var sleepUntil: Date?
    @Published var stopAfterTrack = false
    @Published var pointA: Double?
    @Published var pointB: Double?

    private var byID: [String: Track] = [:]
    private var loadedID: String?
    private var toastTask: Task<Void, Never>?
    private var ticker: AnyCancellable?
    private var loopObserver: AnyCancellable?
    private var sessionPlays = false
    private var unsavedSeconds = 0
    private let file = URL.applicationSupportDirectory.appendingPathComponent("NamiMusic/Library-v1.json")
    var current: Track? { state.queue.current.flatMap { byID[$0] } }
    var tracks: [Track] { state.tracks }
    var favorites: [Track] { tracks.filter { state.liked.contains($0.id) } }
    var recent: [Track] { resolve(state.recent) }
    var queue: [Track] { resolve(state.queue.ids) }
    func resolve(_ ids: [String]) -> [Track] { ids.compactMap { byID[$0] } }
    func liked(_ song: Track) -> Bool { state.liked.contains(song.id) }

    init() {
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                state = try JSONDecoder().decode(CollectionState.self, from: Data(contentsOf: file))
            }
        } catch {
            let backup = file.deletingLastPathComponent().appendingPathComponent("backup-\(UUID()).json")
            try? FileManager.default.copyItem(at: file, to: backup)
            toast("无法读取音乐库 · \(error.localizedDescription)")
        }
        do {
            let demos = try LibraryFiles.demos()
            state.upsert(demos.filter { item in !state.tracks.contains { $0.id == item.id } })
        } catch { toast("试听专辑读取失败，请导入本地音乐") }
        indexTracks()
        engine.onEnd = { [weak self] in self?.ended() }
        engine.onNext = { [weak self] in self?.skip(1) }
        engine.onPrevious = { [weak self] in self?.skip(-1) }
        engine.onFailure = { [weak self] text in self?.toast(text) }
        load(autoplay: false, start: state.position)

        ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            self?.tick()
        }
        loopObserver = engine.$elapsed.sink { [weak self] elapsed in
            guard let self, let a = self.pointA, let b = self.pointB, elapsed >= b, self.engine.isPlaying else { return }
            // Avoid mutating @Published elapsed inside its own willSet callback.
            Task { @MainActor [weak self] in
                guard let self, self.pointB == b, self.engine.elapsed >= b else { return }
                self.engine.seek(to: a)
            }
        }
    }

    private func indexTracks() {
        byID = Dictionary(state.tracks.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        lyrics = Lyrics(current?.lyrics ?? "")
    }

    private func tick() {
        if let sleepUntil, Date() >= sleepUntil {
            engine.pause()
            resetTimer()
            save()
            toast("睡眠定时已结束")
        }
        if engine.isPlaying {
            if engine.isPlaying, !sessionPlays, let current { state.record(current.id); sessionPlays = true }
            unsavedSeconds += 1
            if unsavedSeconds >= 15 { save() }
        } else if unsavedSeconds > 0 { save() }
    }

    func save() {
        if loadedID == state.queue.current { state.position = engine.elapsed }
        if unsavedSeconds > 0 {
            let key = state.dateKey(Date())
            state.listeningSeconds[key, default: 0] += unsavedSeconds
            unsavedSeconds = 0
        }
        do { try JSONEncoder().encode(state).write(to: file, options: .atomic) }
        catch { toast("音乐库保存失败 · \(error.localizedDescription)") }
    }

    func toast(_ text: String) {
        toastTask?.cancel()
        notice = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { self?.notice = nil }
        }
    }

    private func load(autoplay: Bool, start: Double = 0) {
        resetLoop()
        sessionPlays = false
        loadedID = nil
        lyrics = Lyrics(current?.lyrics ?? "")
        guard let song = current else {
            engine.stop()
            expanded = false
            return
        }
        do {
            let data = LibraryFiles.coverURL(song).flatMap { try? Data(contentsOf: $0) }
            try engine.load(url: LibraryFiles.audioURL(song), title: song.title, artist: song.artist,
                            album: song.album, artwork: data, start: start, autoplay: autoplay)
            loadedID = song.id
            if autoplay {
                state.record(song.id)
                sessionPlays = true
            }
        } catch {
            engine.stop()
            state.position = 0
            toast("无法播放《\(song.title)》· \(error.localizedDescription)")
        }
        save()
    }

    func start(_ song: Track, in list: [Track], random: Bool = false) {
        state.queue.start(list.map(\.id), at: song.id, shuffle: random)
        load(autoplay: true)
    }

    func playAll(_ songs: [Track], random: Bool = false) {
        guard let first = random ? songs.randomElement() : songs.first else { return }
        start(first, in: songs, random: random)
    }

    func toggle() {
        guard loadedID != nil else { load(autoplay: true); return }
        if engine.isPlaying { engine.pause() }
        else {
            if engine.elapsed >= engine.duration { sessionPlays = false }
            engine.play()
            if engine.isPlaying, !sessionPlays, let current { state.record(current.id); sessionPlays = true }
        }
        save()
    }

    func skip(_ amount: Int) {
        if state.queue.advance(by: amount) { load(autoplay: true) }
    }

    private func ended() {
        if let a = pointA, pointB != nil { engine.seek(to: a); engine.play(); return }
        if stopAfterTrack {
            resetTimer()
            engine.seek(to: 0)
            sessionPlays = false
            save()
        } else if state.queue.advance(by: 1, automatic: true) {
            load(autoplay: true)
        } else { save() }
    }

    func choose(_ song: Track) {
        state.queue.select(song.id)
        load(autoplay: true)
    }

    func enqueue(_ song: Track) {
        guard song.id != current?.id else { return }
        state.queue.enqueueNext(song.id)
        save()
        toast("下一首播放《\(song.title)》")
    }

    func dequeue(_ song: Track) {
        guard song.id != current?.id else { return }
        state.queue.remove(song.id)
        save()
    }

    func move(_ song: Track, by amount: Int) { state.queue.move(song.id, by: amount); save() }
    func shuffle() { state.queue.shuffle(); save() }
    func repeatMode() {
        state.queue.mode = state.queue.mode.next
        toast(state.queue.mode.rawValue)
        save()
    }

    func toggleLike(_ song: Track) {
        if !state.liked.insert(song.id).inserted { state.liked.remove(song.id) }
        save()
    }

    func create(_ name: String, with song: Track?) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        state.lists.insert(Playlist(name: name, ids: song.map { [$0.id] } ?? []), at: 0)
        save()
        panel = nil
        toast("已创建歌单「\(name)」")
    }

    func toggleMembership(_ song: Track, list: UUID) {
        guard let i = state.lists.firstIndex(where: { $0.id == list }) else { return }
        if state.lists[i].ids.contains(song.id) { state.lists[i].ids.removeAll { $0 == song.id } }
        else { state.lists[i].ids.append(song.id) }
        save()
    }

    func deleteList(_ id: UUID) {
        state.lists.removeAll { $0.id == id }
        save()
        panel = nil
    }

    func delete(_ song: Track) {
        guard !song.isDemo else { return }
        let wasCurrent = song.id == current?.id
        let resume = engine.isPlaying
        if wasCurrent { engine.stop() }
        do {
            try LibraryFiles.remove(song)
            state.delete(song.id)
            indexTracks()
        } catch { toast("移除失败 · \(error.localizedDescription)") }
        if wasCurrent { load(autoplay: resume) }
        save()
    }

    func resetTimer() { sleepUntil = nil; stopAfterTrack = false }
    func resetLoop() { pointA = nil; pointB = nil }

    func importMusic(_ urls: [URL]) async {
        guard !urls.isEmpty, !importing else { return }
        importing = true
        defer { importing = false }
        let result = await LibraryFiles.importFiles(urls, existing: tracks)
        merge(result)
    }

    private func merge(_ result: (tracks: [Track], errors: [String])) {
        let newItems = result.tracks.filter { byID[$0.id] == nil }
        state.upsert(result.tracks)
        indexTracks()
        if !newItems.isEmpty {
            if loadedID == nil { load(autoplay: false) }
            else {
                for song in newItems.reversed() { state.queue.enqueueNext(song.id) }
            }
            tab = .library
        }
        save()
        let summary = "已导入或更新 \(result.tracks.count) 首"
        if let error = result.errors.first {
            toast("\(summary)，\(result.errors.count) 项失败\n\(error)")
        } else { toast(summary) }
    }

    func download(_ address: String) async {
        guard !importing else { return }
        importing = true
        defer { importing = false }
        do {
            let url = try await Online.download(address)
            defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            merge(await LibraryFiles.importFiles([url], existing: tracks))
        } catch { toast("下载失败 · \(error.localizedDescription)") }
    }

    func matchLyrics() async {
        guard let song = current, !fetchingLyrics else { return }
        fetchingLyrics = true
        defer { fetchingLyrics = false }
        do {
            let value = try await Online.lyrics(song)
            guard let i = tracks.firstIndex(where: { $0.id == song.id }) else { return }
            state.tracks[i].lyrics = value
            indexTracks()
            save()
            toast("已匹配《\(song.title)》歌词 · LRCLIB")
        } catch { toast("歌词匹配失败 · \(error.localizedDescription)") }
    }
}
