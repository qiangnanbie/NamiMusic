import Foundation

private var checks = 0
private func check(_ passed: Bool, _ label: String, line: Int = #line) {
    guard passed else {
        print("FAIL main.swift \(line) · \(label)")
        exit(1)
    }
    checks += 1
}

private func testQueue() throws {
    var queue = PlaybackQueue()
    check(!queue.advance(by: 1) && queue.current == nil, "empty queue")
    queue.enqueueNext("a")
    check(queue.ids == ["a"] && queue.current == "a", "enqueue into empty queue")
    queue.start(["a", "b", "b", "c"], at: "missing")
    check(queue.ids == ["a", "b", "c"] && queue.current == "a", "deduplicate and choose first")
    queue.select("missing")
    check(queue.current == "a", "invalid selection ignored")
    queue.advance(by: -1)
    check(queue.current == "c", "previous wraps")
    queue.mode = .off
    check(!queue.advance(by: 1, automatic: true) && queue.current == "c", "stop at end")
    queue.mode = queue.mode.next
    check(queue.mode == .all && queue.advance(by: 1, automatic: true) && queue.current == "a", "repeat all")
    queue.mode = queue.mode.next
    check(queue.mode == .one && queue.advance(by: 1, automatic: true) && queue.current == "a", "repeat one")
    check(queue.advance(by: 1) && queue.current == "b", "manual skip breaks repeat one")
    check(queue.mode.next == .off, "cycle repeat mode")

    queue.shuffle()
    check(queue.shuffled && queue.ids.first == "b" && queue.ids.sorted() == ["a", "b", "c"], "shuffle preserves songs")
    queue.enqueueNext("a")
    queue.enqueueNext("b")
    check(queue.ids == ["b", "a", "c"], "move existing song next without duplicating current")
    queue.enqueueNext("d")
    check(queue.ids == ["b", "d", "a", "c"], "new song goes next")
    let encoded = try JSONEncoder().encode(queue)
    queue = try JSONDecoder().decode(PlaybackQueue.self, from: encoded)
    queue.shuffle()
    check(!queue.shuffled && queue.ids == ["b", "d", "a", "c"], "restore edited unshuffled order")
    queue.move("c", by: -1)
    queue.move("b", by: -1)
    check(queue.ids == ["b", "d", "c", "a"], "move song and guard bounds")
    queue.shuffle()
    queue.shuffle()
    check(queue.ids == ["b", "d", "c", "a"], "move persists across shuffle")
    queue.remove("b")
    check(queue.current == "d", "removal selects successor")
    queue.select("a")
    queue.remove("a")
    check(queue.current == "d", "removing last wraps")
    queue.remove("c")
    queue.remove("d")
    check(queue.current == nil && queue.ids.isEmpty, "remove all")
}

private func testLibrary() throws {
    var state = CollectionState()
    var a = Track(id: "a", title: "夜航", artist: "Nami", album: "远方", audio: "a.mp3",
                  cover: nil, lyrics: "", duration: 70, isDemo: false)
    let b = Track(id: "b", title: "潮汐", artist: "Nami", album: "远方", audio: "b.mp3",
                  cover: "b.jpg", lyrics: "", duration: 60, isDemo: true)
    state.upsert([a, b])
    check(state.queue.current == "a" && state.queue.ids == ["a", "b"], "first import populates queue")
    a.lyrics = "新歌词"
    state.upsert([a])
    check(state.tracks == [a, b], "metadata update preserves order")
    check(a.matches("夜 Nami 远方") && !a.matches("夜 潮"), "multi-term search")
    state.position = 18.25
    state.liked = ["a", "b"]
    state.record("a")
    state.record("b")
    state.record("a")
    state.lists = [Playlist(name: "夜晚", ids: ["a", "b"])]
    state.listeningSeconds["2026-12-01"] = 75
    let data = try JSONEncoder().encode(state)
    var restored = try JSONDecoder().decode(CollectionState.self, from: data)
    check(restored.tracks == state.tracks && restored.queue == state.queue && restored.position == 18.25, "resume state")
    check(restored.liked == state.liked && restored.lists == state.lists, "library persistence")
    check(restored.recent == ["a", "b"] && restored.plays["a"] == 2, "recent deduplication and play counts")
    check(restored.listeningSeconds == state.listeningSeconds, "listening report")
    restored.delete("a")
    check(restored.queue.current == "b" && restored.position == 0, "reset deleted playback position")
    check(restored.tracks == [b] && restored.liked == ["b"] && restored.lists[0].ids == ["b"], "clean up references")
    check(restored.plays["a"] == nil && restored.recent == ["b"], "clean up history")
    restored.delete("b")
    check(restored.tracks.isEmpty && restored.queue.current == nil, "empty library")
}

private func testLyrics() {
    let lyrics = Lyrics("""
        [ti:夜航]
        [offset:+250]
        [00:20:50]尾声
        [00:03.00][00:13.50]你<00:03.20>好<00:04.25>🌊
        [00:01.5]前奏
        """)
    check(lyrics.synced && lyrics.lines.map(\.start) == [1.25, 2.75, 13.25, 20.25], "offset, fractions and sorting")
    check(lyrics.active(at: 1) == nil && lyrics.active(at: 2.75) == 1, "first and exact timestamps")
    check(lyrics.active(at: 20.24) == 2 && lyrics.active(at: 99) == 3, "last active line")
    let line = lyrics.lines[1]
    check(line.text == "你好🌊" && line.highlighted(at: 2.74).isEmpty, "remove word tags")
    check(line.highlighted(at: 2.75) == "你" && line.highlighted(at: 3.0) == "你好", "progressive highlight")
    check(line.highlighted(at: 4.0) == "你好🌊", "Unicode lyric boundaries")
    check(lyrics.lines[2].highlighted(at: 13.51) == "你好", "word timing on repeated lines")
    check(Lyrics("[offset:-750]\n[00:01]a").lines.first?.start == 1.75, "negative offset")
    check(Lyrics("[offset:1000]\n[00:00.5]b").lines.first?.start == 0, "clamp to zero")
    let plain = Lyrics("[ar:演奏者]\r\n未同步\r\n\n歌词")
    check(!plain.synced && plain.lines.map(\.text) == ["未同步", "歌词"] && plain.active(at: 0) == nil, "plain lyrics")
    check(Lyrics("").lines.isEmpty && Lyrics("[00:05]").lines.isEmpty, "empty lyrics")
}

private func testDisplay() {
    check(clockText(0) == "0:00" && clockText(65.9) == "1:05" && clockText(3600) == "60:00", "clock formatting")
    check([Double.nan, .infinity, -1].allSatisfy { clockText($0) == "0:00" }, "invalid times")
    var bar = BarMotion()
    bar.update(offset: 45, limit: 120)
    check(!bar.compact, "small scroll keeps tab labels")
    bar.update(offset: 46, limit: 120)
    check(bar.compact, "collapse after 46 points")
    bar.update(offset: 170, limit: 120)
    bar.update(offset: 99, limit: 120)
    check(bar.compact, "bottom overscroll and 21-point reversal stay compact")
    bar.update(offset: 98, limit: 120)
    check(!bar.compact, "expand after 22-point reversal")
    bar.update(offset: -20, limit: 120)
    bar.update(offset: 55, limit: 120)
    check(bar.compact, "top bounce resets movement")
    bar.update(offset: 55, limit: 59)
    check(!bar.compact, "short pages always show navigation")
}

try testQueue()
try testLibrary()
testLyrics()
testDisplay()
print("PASS · \(checks) checks for playback, library, lyrics and navigation")
