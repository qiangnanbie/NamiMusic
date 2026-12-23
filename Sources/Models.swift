import Foundation

struct Track: Identifiable, Hashable, Codable, Sendable {
    let id: String
    var title: String
    var artist: String
    var album: String
    var audio: String
    var cover: String?
    var lyrics: String
    var duration: Double
    var isDemo: Bool
}

extension Track {
    func matches(_ query: String) -> Bool {
        let text = [title, artist, album].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { text.localizedStandardContains(String($0)) }
    }
}

struct Playlist: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var ids: [String] = []
}

enum RepeatMode: String, Codable, CaseIterable {
    case off = "顺序播放", all = "列表循环", one = "单曲循环"
    var next: Self { self == .off ? .all : self == .all ? .one : .off }
}

struct PlaybackQueue: Codable, Equatable {
    private(set) var ids: [String] = []
    private(set) var current: String?
    private(set) var shuffled = false
    private var original: [String] = []
    var mode = RepeatMode.all

    mutating func start(_ items: [String], at id: String, shuffle: Bool = false) {
        var seen = Set<String>()
        original = items.filter { seen.insert($0).inserted }
        current = seen.contains(id) ? id : original.first
        shuffled = shuffle
        rebuild()
    }

    private mutating func rebuild() {
        if shuffled, let current {
            ids = [current] + original.filter { $0 != current }.shuffled()
        } else {
            ids = original
        }
    }

    mutating func shuffle() {
        shuffled.toggle()
        rebuild()
    }

    mutating func select(_ id: String) {
        guard ids.contains(id) else { return }
        current = id
    }

    // Manual next/previous always allow leaving a one-song loop.
    @discardableResult
    mutating func advance(by step: Int, automatic: Bool = false) -> Bool {
        guard let current, let index = ids.firstIndex(of: current) else { return false }
        if automatic && mode == .one { return true }
        if automatic && mode == .off && index + step >= ids.count { return false }
        self.current = ids[((index + step) % ids.count + ids.count) % ids.count]
        return true
    }

    mutating func enqueueNext(_ id: String) {
        guard let current else { start([id], at: id); return }
        guard id != current else { return }
        func insert(into list: inout [String]) {
            list.removeAll { $0 == id }
            let at = list.firstIndex(of: current).map { $0 + 1 } ?? list.count
            list.insert(id, at: at)
        }
        insert(into: &ids)
        insert(into: &original)
    }

    mutating func remove(_ id: String) {
        guard let index = ids.firstIndex(of: id) else { return }
        ids.remove(at: index)
        original.removeAll { $0 == id }
        if current == id { current = index < ids.count ? ids[index] : ids.first }
    }

    mutating func move(_ id: String, by step: Int) {
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + step) else { return }
        ids.swapAt(index, index + step)
        if !shuffled { original = ids }
    }
}

struct CollectionState: Codable {
    var tracks: [Track] = []
    var liked: Set<String> = []
    var lists: [Playlist] = []
    var recent: [String] = []
    var plays: [String: Int] = [:]
    var listeningSeconds: [String: Int] = [:]
    var queue = PlaybackQueue()
    var position: Double = 0

    mutating func upsert(_ items: [Track]) {
        var index = Dictionary(uniqueKeysWithValues: tracks.enumerated().map { ($1.id, $0) })
        for track in items {
            if let i = index[track.id] { tracks[i] = track }
            else {
                index[track.id] = tracks.count
                tracks.append(track)
            }
        }
        if queue.current == nil, let first = tracks.first {
            queue.start(tracks.map(\.id), at: first.id)
        }
    }

    mutating func delete(_ id: String) {
        tracks.removeAll { $0.id == id }
        liked.remove(id)
        plays[id] = nil
        recent.removeAll { $0 == id }
        for i in lists.indices { lists[i].ids.removeAll { $0 == id } }
        if queue.current == id { position = 0 }
        queue.remove(id)
        if queue.current == nil, let first = tracks.first {
            queue.start(tracks.map(\.id), at: first.id)
        }
    }

    mutating func record(_ id: String) {
        plays[id, default: 0] += 1
        recent.removeAll { $0 == id }
        recent.insert(id, at: 0)
        recent = Array(recent.prefix(500))
    }

    func dateKey(_ date: Date) -> String {
        let fields = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return "\(fields.year ?? 0)-\(fields.month ?? 0)-\(fields.day ?? 0)"
    }
}

func clockText(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds >= 0 && seconds < 1e9 else { return "0:00" }
    let whole = Int(seconds)
    return String(format: "%d:%02d", whole / 60, whole % 60)
}

// A scroll reversal gets a small dead zone so momentum and bouncing do not toggle the bar.
struct BarMotion {
    private(set) var compact = false
    private var pivot = 0.0
    mutating func update(offset: Double, limit: Double) {
        let position = min(max(offset, 0), max(0, limit))
        if position < 12 || limit < 60 {
            self = BarMotion()
        } else if compact {
            pivot = max(pivot, position)
            if pivot - position >= 22 { compact = false; pivot = position }
        } else {
            pivot = min(pivot, position)
            if position - pivot >= 46 { compact = true; pivot = position }
        }
    }
}
