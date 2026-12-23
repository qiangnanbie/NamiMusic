import SwiftUI
#if os(macOS)
import AppKit
private typealias PlatformImage = NSImage
#else
import UIKit
private typealias PlatformImage = UIImage
#endif

extension Color {
    static let coral = Color(red: 0.98, green: 0.255, blue: 0.31)
    static let paper: Color = {
        #if os(macOS)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color(uiColor: .systemBackground)
        #endif
    }()
}

@MainActor
struct Artwork: View {
    let track: Track
    var radius = 12.0
    private static let cache: NSCache<NSURL, PlatformImage> = {
        let cache = NSCache<NSURL, PlatformImage>()
        cache.countLimit = 36
        return cache
    }()

    private var image: Image? {
        guard let url = LibraryFiles.coverURL(track) else { return nil }
        let key = url as NSURL
        guard let picture = Self.cache.object(forKey: key) ?? PlatformImage(contentsOfFile: url.path) else { return nil }
        Self.cache.setObject(picture, forKey: key)
        #if os(macOS)
        return Image(nsImage: picture)
        #else
        return Image(uiImage: picture)
        #endif
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            if let image {
                image.resizable().scaledToFill().frame(width: width, height: height)
            } else {
                let hue = Double(track.title.utf8.reduce(0) { ($0 + Int($1)) % 360 }) / 360
                LinearGradient(colors: [Color(hue: hue, saturation: 0.56, brightness: 0.94),
                                        Color(hue: hue, saturation: 0.81, brightness: 0.27)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .overlay {
                        Image(systemName: "music.note").font(.system(size: min(width, height) * 0.38))
                            .foregroundStyle(.white.opacity(0.8))
                    }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .accessibilityHidden(true)
    }
}

struct RoundButton: View {
    let name: String
    let symbol: String
    var filled = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                .frame(width: 36, height: 36)
                .background(.primary.opacity(filled ? 0.2 : 0.07), in: Circle())
                .frame(minWidth: 42, minHeight: 44)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}

struct TransportButton: View {
    let name: String
    let symbol: String
    var size: CGFloat = 21
    var on = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(minWidth: 40, minHeight: 44)
                .background(.primary.opacity(on ? 0.2 : 0), in: RoundedRectangle(cornerRadius: 12))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(name).help(name)
    }
}

struct PlayButton: View {
    @EnvironmentObject private var store: MusicStore
    @ObservedObject var engine: AudioEngine
    var size: CGFloat = 22

    var body: some View {
        TransportButton(name: engine.isPlaying ? "暂停" : "播放", symbol: engine.isPlaying ? "pause.fill" : "play.fill",
                        size: size) { store.toggle() }
    }
}

struct LikeButton: View {
    @EnvironmentObject private var store: MusicStore
    let song: Track
    var body: some View {
        let liked = store.liked(song)
        Button { store.toggleLike(song) } label: {
            Image(systemName: liked ? "heart.fill" : "heart").font(.system(size: 21, weight: .medium))
                .symbolEffect(.bounce, value: liked)
                .foregroundStyle(liked ? Color.coral : Color.primary)
                .frame(width: 40, height: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(liked ? "取消喜欢" : "喜欢")
    }
}

struct TrackMenu: View {
    @EnvironmentObject private var store: MusicStore
    let song: Track
    var body: some View {
        Menu {
            Button { store.toggleLike(song) } label: {
                Label(store.liked(song) ? "取消喜欢" : "喜欢", systemImage: store.liked(song) ? "heart.slash" : "heart")
            }
            if store.current?.id != song.id {
                Button { store.enqueue(song) } label: { Label("下一首播放", systemImage: "text.insert") }
            }
            Button { store.panel = .save(song) } label: { Label("添加到歌单", systemImage: "text.badge.plus") }
            if !song.isDemo {
                Divider()
                Button(role: .destructive) { store.pendingRemoval = song } label: {
                    Label("从音乐库移除", systemImage: "trash")
                }
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 17, weight: .bold))
                .frame(width: 36, height: 44).contentShape(Rectangle())
        }
        #if os(macOS)
        .menuStyle(.borderlessButton)
        #endif
        .menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("更多操作")
    }
}

struct SongRow: View {
    @EnvironmentObject private var store: MusicStore
    let song: Track
    let list: [Track]
    var menu = true
    var accessory: String? = nil
    var choose: (() -> Void)? = nil

    var body: some View {
        let selected = store.current?.id == song.id
        HStack(spacing: 4) {
            Button {
                if let choose { choose() }
                else { store.start(song, in: list) }
            } label: {
                HStack(spacing: 12) {
                    Artwork(track: song, radius: 8).frame(width: 52, height: 52)
                        .overlay {
                            if selected {
                                Image(systemName: "waveform").font(.headline)
                                    .foregroundStyle(.white).frame(width: 52, height: 52)
                                    .background(.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 5) {
                            Text(song.title).font(.body.weight(.medium))
                                .foregroundStyle(selected ? Color.coral : Color.primary)
                            if store.liked(song) { Image(systemName: "heart.fill").font(.caption2).foregroundStyle(Color.coral) }
                        }
                        Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                    }.lineLimit(1)
                    Spacer(minLength: 2)
                    Text(accessory ?? clockText(song.duration)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
            if menu { TrackMenu(song: song) }
        }
        .padding(.vertical, 7)
        .overlay(alignment: .bottom) { Divider().padding(.leading, 64) }
    }
}

struct SongList: View {
    let songs: [Track]
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(songs) { song in SongRow(song: song, list: songs) }
        }
    }
}

struct PlayPair: View {
    @EnvironmentObject private var store: MusicStore
    let songs: [Track]
    var body: some View {
        HStack(spacing: 12) {
            ForEach([false, true], id: \.self) { random in
                Button { store.playAll(songs, random: random) } label: {
                    Label(random ? "随机播放" : "全部播放", systemImage: random ? "shuffle" : "play.fill")
                        .font(.subheadline.bold()).foregroundStyle(Color.coral)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.coral.opacity(0.10), in: RoundedRectangle(cornerRadius: 13))
                }.buttonStyle(.plain)
            }
        }.disabled(songs.isEmpty)
    }
}

struct Notice: View {
    @EnvironmentObject private var store: MusicStore
    var body: some View {
        if let message = store.notice {
            Text(message).font(.callout.weight(.medium)).multilineTextAlignment(.center)
                .padding(.horizontal, 18).padding(.vertical, 12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: .black.opacity(0.1), radius: 12, y: 4)
                .padding().allowsHitTesting(false)
        }
    }
}
