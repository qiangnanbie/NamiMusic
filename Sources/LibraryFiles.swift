import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum LibraryFiles {
    private static let demoRoot = (Bundle.main.resourceURL ?? Bundle.main.bundleURL)
        .appendingPathComponent("Demo", isDirectory: true)
    private static let mediaRoot = URL.applicationSupportDirectory
        .appendingPathComponent("NamiMusic/Media", isDirectory: true)

    private struct Demo: Decodable {
        let id, title, artist, album, audio, cover, lyrics: String
    }

    private struct ImportError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func demos() throws -> [Track] {
        let data = try Data(contentsOf: demoRoot.appendingPathComponent("tracks.json"))
        return try JSONDecoder().decode([Demo].self, from: data).map { song in
            let length = try duration(of: demoRoot.appendingPathComponent(song.audio))
            return Track(id: song.id, title: song.title, artist: song.artist, album: song.album,
                         audio: song.audio, cover: song.cover, lyrics: song.lyrics,
                         duration: length, isDemo: true)
        }
    }

    static func audioURL(_ track: Track) -> URL {
        (track.isDemo ? demoRoot : mediaRoot).appendingPathComponent(track.audio)
    }

    static func coverURL(_ track: Track) -> URL? {
        track.cover.map { (track.isDemo ? demoRoot : mediaRoot).appendingPathComponent($0) }
    }

    static func remove(_ track: Track) throws {
        // Only delete our UUID directory. Never use a metadata path as a deletion target.
        guard !track.isDemo, let uuid = UUID(uuidString: track.id) else { return }
        let folder = mediaRoot.appendingPathComponent(uuid.uuidString, isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.removeItem(at: folder)
        }
    }

    static func importFiles(_ urls: [URL], existing: [Track]) async -> (tracks: [Track], errors: [String]) {
        var changed: [Track] = []
        var errors: [String] = []
        // Import audio first so the order of selection in Files doesn't matter.
        for url in urls where url.pathExtension.lowercased() != "lrc" {
            do { changed.append(try await importAudio(url)) }
            catch { errors.append("\(url.lastPathComponent) · \(error.localizedDescription)") }
        }

        let added = changed
        for url in urls where url.pathExtension.lowercased() == "lrc" {
            let name = url.deletingPathExtension().lastPathComponent
            func matches(_ track: Track) -> Bool {
                let stem = audioURL(track).deletingPathExtension().lastPathComponent
                return stem.caseInsensitiveCompare(name) == .orderedSame
            }
            var candidates = added.filter(matches)
            if candidates.isEmpty { candidates = existing.filter(matches) }
            guard candidates.count == 1, var track = candidates.first else {
                let reason = candidates.isEmpty ? "找不到同名音频" : "有多首同名音频，请同时选择一首音频和歌词"
                errors.append("\(url.lastPathComponent) · \(reason)")
                continue
            }
            do {
                track.lyrics = try readSelectedFile(url, readLyrics)
                if let index = changed.firstIndex(where: { $0.id == track.id }) {
                    changed[index] = track
                } else {
                    changed.append(track)
                }
            } catch { errors.append("\(url.lastPathComponent) · \(error.localizedDescription)") }
        }
        return (changed, errors)
    }

    private static func readSelectedFile<T>(_ url: URL, _ body: @escaping (URL) throws -> T) throws -> T {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        var error: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { file in
            result = Result {
                guard try file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw CocoaError(.fileReadUnsupportedScheme)
                }
                return try body(file)
            }
        }
        if let error { throw error }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }

    private static func duration(of file: URL) throws -> Double {
        let reader = try AVAudioFile(forReading: file)
        let length = Double(reader.length) / reader.processingFormat.sampleRate
        guard length.isFinite, length > 0 else { throw CocoaError(.fileReadCorruptFile) }
        return length
    }

    private static func importAudio(_ source: URL) async throws -> Track {
        let id = UUID().uuidString
        let folder = mediaRoot.appendingPathComponent(id, isDirectory: true)
        let name = source.lastPathComponent
        let file = folder.appendingPathComponent(name)
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let length: Double
        do {
            length = try readSelectedFile(source) { original in
                guard let seconds = try? duration(of: original) else {
                    throw ImportError(message: "无法播放此音频格式或文件已损坏")
                }
                try manager.copyItem(at: original, to: file)
                return seconds
            }
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }

        let asset = AVURLAsset(url: file)
        let items = (try? await asset.load(.commonMetadata)) ?? []
        func text(_ key: AVMetadataKey, fallback: String) async -> String {
            guard let item = items.first(where: { $0.commonKey == key }),
                  let value = try? await item.load(.stringValue) else { return fallback }
            let clean = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? fallback : clean
        }
        let coverFile = folder.appendingPathComponent("cover.jpg")
        var cover: String?
        if !manager.fileExists(atPath: coverFile.path),
           let picture = items.first(where: { $0.commonKey == .commonKeyArtwork }),
           let data = try? await picture.load(.dataValue), saveCover(data, to: coverFile) {
            cover = id + "/cover.jpg"
        }
        let title = await text(.commonKeyTitle, fallback: source.deletingPathExtension().lastPathComponent)
        let artist = await text(.commonKeyArtist, fallback: "未知艺人")
        let album = await text(.commonKeyAlbumName, fallback: "未知专辑")
        let lyrics = (try? await asset.load(.lyrics)) ?? ""
        return Track(id: id, title: title, artist: artist, album: album, audio: id + "/" + name,
                     cover: cover, lyrics: lyrics, duration: length, isDemo: false)
    }

    private static func saveCover(_ data: Data, to file: URL) -> Bool {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 1024]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let dest = CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    private static func readLyrics(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let limit = 2 * 1024 * 1024
        let data = try handle.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ImportError(message: "歌词文件超过 2 MB") }
        let encoding: String.Encoding
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) { encoding = .utf16 }
        else if data.starts(with: [0x5B, 0x00]) { encoding = .utf16LittleEndian }
        else if data.starts(with: [0x00, 0x5B]) { encoding = .utf16BigEndian }
        else { encoding = .utf8 }
        let trim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        guard let text = String(data: data, encoding: encoding)?.trimmingCharacters(in: trim),
              !text.isEmpty, !text.contains("\0") else {
            throw ImportError(message: "请使用非空的 UTF-8 或 UTF-16 歌词文件")
        }
        return text
    }
}
