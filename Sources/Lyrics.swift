import Foundation

struct LyricLine: Equatable {
    struct Word: Equatable {
        let start: Double
        let text: String
    }
    let start: Double
    let text: String
    var words: [Word] = []

    func highlighted(at time: Double) -> String {
        words.prefix(while: { $0.start <= time }).map(\.text).joined()
    }
}

struct Lyrics {
    let lines: [LyricLine]
    let synced: Bool

    init(_ source: String) {
        let tags = try! NSRegularExpression(pattern: #"\[(\d+):([0-5]?\d)(?:[.:](\d+))?\]"#)
        let stamps = try! NSRegularExpression(pattern: #"<(\d+):([0-5]?\d)(?:[.:](\d+))?>"#)
        let offsetTag = try! NSRegularExpression(pattern: #"(?i)\[offset:\s*([+-]?\d+)\]"#)
        let raw = source as NSString
        var offset = 0.0
        if let result = offsetTag.firstMatch(in: source, range: NSRange(location: 0, length: raw.length)) {
            offset = (Double(raw.substring(with: result.range(at: 1))) ?? 0) / 1000
        }
        func seconds(_ match: NSTextCheckingResult, in text: NSString) -> Double {
            let minutes = Double(text.substring(with: match.range(at: 1))) ?? 0
            let sec = Double(text.substring(with: match.range(at: 2))) ?? 0
            let part = match.range(at: 3)
            let fraction = part.location == NSNotFound ? 0 : (Double("0." + text.substring(with: part)) ?? 0)
            return max(0, minutes * 60 + sec + fraction - offset)
        }

        var timed: [LyricLine] = [], plain: [LyricLine] = []
        for rawLine in source.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let text = line as NSString
            let matches = tags.matches(in: line, range: NSRange(location: 0, length: text.length))
            guard let end = matches.last else {
                if !(line.hasPrefix("[") && line.hasSuffix("]") && line.contains(":")) {
                    plain.append(LyricLine(start: 0, text: line))
                }
                continue
            }
            let body = text.substring(from: NSMaxRange(end.range)).trimmingCharacters(in: .whitespaces)
            let value = body as NSString
            let range = NSRange(location: 0, length: value.length)
            let markers = stamps.matches(in: body, range: range)
            let clean = stamps.stringByReplacingMatches(in: body, range: range, withTemplate: "")
            guard !clean.isEmpty else { continue }
            for match in matches {
                let time = seconds(match, in: text)
                let delta = time - seconds(matches[0], in: text)
                var words: [LyricLine.Word] = []
                if let first = markers.first, first.range.location > 0 {
                    words.append(.init(start: time, text: value.substring(to: first.range.location)))
                }
                for (i, marker) in markers.enumerated() {
                    let from = NSMaxRange(marker.range)
                    let to = i + 1 < markers.count ? markers[i + 1].range.location : value.length
                    let part = value.substring(with: NSRange(location: from, length: to - from))
                    if !part.isEmpty {
                        words.append(.init(start: seconds(marker, in: value) + delta, text: part))
                    }
                }
                timed.append(.init(start: time, text: clean, words: words))
            }
        }
        synced = !timed.isEmpty
        lines = synced ? timed.sorted { $0.start < $1.start } : plain
    }

    func active(at time: Double) -> Int? {
        guard synced else { return nil }
        var left = 0, right = lines.count
        while left < right {
            let middle = (left + right) / 2
            if lines[middle].start <= time { left = middle + 1 } else { right = middle }
        }
        return left == 0 ? nil : left - 1
    }
}
