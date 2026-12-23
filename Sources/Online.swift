import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum Online {
    private struct Problem: LocalizedError {
        var message: String
        var errorDescription: String? { message }
        init(_ message: String) { self.message = message }
    }

    static func download(_ input: String) async throws -> URL {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.host != nil else { throw Problem("请输入 HTTPS 音频直链") }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let (temporary, response) = try await session.download(from: url)
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
              http.url?.scheme?.lowercased() == "https" else { throw Problem("音频链接不可用") }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        do {
            let filename = (response.suggestedFilename ?? url.lastPathComponent) as NSString
            let name = filename.lastPathComponent
            guard !["", ".", "..", "/"].contains(name) else { throw Problem("无法识别文件名") }
            let file = folder.appendingPathComponent(name)
            try FileManager.default.moveItem(at: temporary, to: file)
            return file
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    static func lyrics(_ track: Track) async throws -> String {
        struct Result: Decodable { let syncedLyrics: String?; let plainLyrics: String? }
        var url = URLComponents(string: "https://lrclib.net/api/get")!
        url.queryItems = [URLQueryItem(name: "track_name", value: track.title),
                          URLQueryItem(name: "artist_name", value: track.artist),
                          URLQueryItem(name: "album_name", value: track.album),
                          URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))]
        guard let endpoint = url.url else { throw Problem("歌曲信息有误") }
        var request = URLRequest(url: endpoint, timeoutInterval: 15)
        request.setValue("NamiMusic/1.0", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Problem("没有找到匹配歌词") }
        let item = try JSONDecoder().decode(Result.self, from: data)
        guard let value = [item.syncedLyrics, item.plainLyrics].compactMap({ $0 }).first(where: { !$0.isEmpty })
        else { throw Problem("暂无歌词") }
        return value
    }
}
