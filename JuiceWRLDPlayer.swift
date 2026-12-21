import SwiftUI
import SwiftData
import AVFoundation
import MediaPlayer
import UniformTypeIdentifiers
import UIKit

@Model final class Track {
    var id: UUID
    var title: String
    var artist: String
    var album: String
    var category: String
    var project: String
    var notes: String
    var fileName: String
    var duration: Double
    var addedAt: Date
    var plays: Int
    var lastPlayed: Date?
    var favorite: Bool
    var artwork: Data?
    init(title: String, artist: String = "Juice WRLD", album: String = "", category: String = "Released", project: String = "", notes: String = "", fileName: String, duration: Double = 0, artwork: Data? = nil) {
        id = UUID(); self.title = title; self.artist = artist; self.album = album; self.category = category; self.project = project; self.notes = notes; self.fileName = fileName; self.duration = duration; self.artwork = artwork; addedAt = .now; plays = 0; favorite = false
    }
}

@main struct JuiceWRLDPlayerApp: App {
    var body: some Scene {
        WindowGroup { RootView().preferredColorScheme(.dark) }
            .modelContainer(for: Track.self)
    }
}

@MainActor final class Player: ObservableObject {
    static let shared = Player()
    @Published var current: Track?
    @Published var queue: [Track] = []
    @Published var playing = false
    @Published var progress: Double = 0
    @Published var duration: Double = 0
    @Published var shuffle = false
    @Published var repeatOne = false
    private var player: AVPlayer?
    private var observer: Any?
    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in Task { @MainActor in self?.resume() }; return .success }
        center.pauseCommand.addTarget { [weak self] _ in Task { @MainActor in self?.pause() }; return .success }
        center.nextTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.next() }; return .success }
        center.previousTrackCommand.addTarget { [weak self] _ in Task { @MainActor in self?.previous() }; return .success }
    }
    func play(_ track: Track, from tracks: [Track]? = nil) {
        if let tracks { queue = tracks }
        current = track
        let url = Self.libraryURL.appendingPathComponent(track.fileName)
        track.plays += 1; track.lastPlayed = .now
        player?.pause(); player = AVPlayer(url: url)
        duration = track.duration; progress = 0; player?.play(); playing = true
        if let observer { player?.removeTimeObserver(observer) }
        observer = player?.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.5, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in self?.progress = time.seconds.isFinite ? time.seconds : 0; self?.updateNowPlaying() }
        }
        updateNowPlaying()
    }
    static var libraryURL: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("ImportedAudio", isDirectory: true) }
    func resume() { player?.play(); playing = true }
    func pause() { player?.pause(); playing = false }
    func toggle() { playing ? pause() : resume() }
    func seek(_ value: Double) { player?.seek(to: CMTime(seconds: value, preferredTimescale: 600)); progress = value }
    func next() { guard !queue.isEmpty else { return }; let index = queue.firstIndex(where: { $0.id == current?.id }) ?? -1; play(shuffle ? queue.randomElement()! : queue[(index + 1) % queue.count]) }
    func previous() { if progress > 3 { seek(0); return }; guard !queue.isEmpty else { return }; let index = queue.firstIndex(where: { $0.id == current?.id }) ?? 0; play(queue[(index - 1 + queue.count) % queue.count]) }
    private func updateNowPlaying() {
        guard let t = current else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: t.title, MPMediaItemPropertyArtist: t.artist, MPMediaItemPropertyAlbumTitle: t.album, MPMediaItemPropertyPlaybackDuration: duration, MPNowPlayingInfoPropertyElapsedPlaybackTime: progress, MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0]
    }
}

struct RootView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \Track.addedAt, order: .reverse) private var tracks: [Track]
    @StateObject private var player = Player.shared
    @State private var tab = 0
    @State private var showImport = false
    var body: some View {
        ZStack {
            LinearGradient(colors: [.black, Color(red: 0.08, green: 0.035, blue: 0.10), .black], startPoint: .topLeading, endPoint: .bottomTrailing).ignoresSafeArea()
            VStack(spacing: 0) {
                Group { switch tab {
                case 0: ListenView(tracks: tracks, importAction: { showImport = true })
                case 1: BrowseView(tracks: tracks)
                case 2: LibraryView(tracks: tracks, importAction: { showImport = true })
                default: SearchView(tracks: tracks)
                }}.frame(maxWidth: .infinity, maxHeight: .infinity)
                if player.current != nil { MiniPlayer().padding(.horizontal, 12).padding(.bottom, 6) }
                HStack { tabButton("Listen Now", "play.rectangle.fill", 0); tabButton("Browse", "square.grid.2x2", 1); tabButton("Library", "music.note.list", 2); tabButton("Search", "magnifyingglass", 3) }
                    .padding(.top, 9).padding(.bottom, 4).background(.ultraThinMaterial)
            }
        }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [.audio], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result else { return }
            Task { for url in urls { await importTrack(url) } }
        }
    }
    private func tabButton(_ name: String, _ icon: String, _ value: Int) -> some View { Button { tab = value } label: { VStack(spacing: 4) { Image(systemName: icon).font(.system(size: 19)); Text(name).font(.caption2) }.foregroundStyle(tab == value ? Color.pink : .secondary).frame(maxWidth: .infinity) } }
    @MainActor private func importTrack(_ url: URL) async {
        let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            try FileManager.default.createDirectory(at: Player.libraryURL, withIntermediateDirectories: true)
            let dest = Player.libraryURL.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
            try FileManager.default.copyItem(at: url, to: dest)
            let asset = AVURLAsset(url: dest)
            let duration = try await asset.load(.duration).seconds
            let metadata = try await asset.load(.commonMetadata)
            func value(_ id: AVMetadataIdentifier) async -> String? { try? await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: id).first?.load(.stringValue) }
            let title = await value(.commonIdentifierTitle) ?? url.deletingPathExtension().lastPathComponent
            let album = await value(.commonIdentifierAlbumName) ?? ""
            let artist = await value(.commonIdentifierArtist) ?? "Juice WRLD"
            let art = try? await AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork).first?.load(.dataValue)
            context.insert(Track(title: title, artist: artist, album: album, fileName: dest.lastPathComponent, duration: duration.isFinite ? duration : 0, artwork: art))
        } catch { print("Import failed: \(error)") }
    }
}

struct TrackRow: View {
    let track: Track
    let all: [Track]
    @Environment(\.modelContext) private var context
    @StateObject private var player = Player.shared
    var body: some View { Button { player.play(track, from: all) } label: { HStack(spacing: 12) { Artwork(track: track, size: 52); VStack(alignment: .leading, spacing: 3) { Text(track.title).font(.body.weight(.medium)).lineLimit(1); Text(track.album.isEmpty ? track.category : track.album).font(.caption).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); if track.favorite { Image(systemName: "heart.fill").foregroundStyle(.pink) }; Image(systemName: "ellipsis").foregroundStyle(.secondary) }.padding(.vertical, 5) }.buttonStyle(.plain).contextMenu { Button(track.favorite ? "Remove Favourite" : "Add to Favourites", systemImage: "heart") { track.favorite.toggle() }; Button("Delete Import", systemImage: "trash", role: .destructive) { try? FileManager.default.removeItem(at: Player.libraryURL.appendingPathComponent(track.fileName)); context.delete(track) } } }
}
struct Artwork: View { let track: Track; let size: CGFloat; var body: some View { Group { if let data = track.artwork, let image = UIImage(data: data) { Image(uiImage: image).resizable().scaledToFill() } else { ZStack { LinearGradient(colors: [.purple.opacity(0.7), .red.opacity(0.55), .black], startPoint: .topLeading, endPoint: .bottomTrailing); Image(systemName: "waveform").font(.system(size: size * 0.35)).foregroundStyle(.white.opacity(0.8)) } } }.frame(width: size, height: size).clipShape(RoundedRectangle(cornerRadius: size * 0.15)) } }
struct ListenView: View {
    let tracks: [Track]; let importAction: () -> Void
    var body: some View { NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 26) { VStack(alignment: .leading, spacing: 6) { Text("YOUR SOUND, YOUR WAY").font(.caption.weight(.bold)).tracking(2).foregroundStyle(.pink); Text("Listen Now").font(.largeTitle.bold()); Text("A personal home for your Juice WRLD collection.").font(.subheadline).foregroundStyle(.secondary) }.padding(.top, 14)
        HStack { Image(systemName: "waveform.circle.fill").font(.largeTitle).foregroundStyle(.pink); VStack(alignment: .leading) { Text("Your library").font(.headline); Text("\(tracks.count) imported tracks").font(.caption).foregroundStyle(.secondary) }; Spacer(); Button(action: importAction) { Image(systemName: "plus").font(.headline).padding(10).background(.ultraThinMaterial, in: Circle()) } }.padding(16).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        section("Recently Added", tracks: Array(tracks.prefix(6)))
        section("Most Played", tracks: tracks.sorted { $0.plays > $1.plays }.filter { $0.plays > 0 }.prefix(6).map{$0})
        section("Favourites", tracks: tracks.filter(\.favorite))
        if tracks.isEmpty { ContentUnavailableView("Start your library", systemImage: "music.note", description: Text("Import audio from Files to begin.")) }
    }.padding(20) }.navigationBarHidden(true) } }
    private func section(_ title: String, tracks: [Track]) -> some View { VStack(alignment: .leading, spacing: 8) { Text(title).font(.title3.bold()); ForEach(tracks) { TrackRow(track: $0, all: self.tracks) } } }
}
struct BrowseView: View {
    let tracks: [Track]
    let categories = ["Released", "Unreleased", "Stems", "Studio Sessions", "Remasters", "Miscellaneous"]
    var body: some View { NavigationStack { ScrollView { VStack(alignment: .leading, spacing: 22) { Text("Browse").font(.largeTitle.bold()).padding(.top, 14); Text("Your collection, organized by sound and era.").foregroundStyle(.secondary)
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) { ForEach(categories, id: \.self) { cat in NavigationLink { CategoryView(category: cat, tracks: tracks.filter { $0.category == cat }, all: tracks) } label: { VStack(alignment: .leading, spacing: 12) { Image(systemName: icon(cat)).font(.title2).foregroundStyle(.pink); Text(cat).font(.headline); Text("\(tracks.filter { $0.category == cat }.count) tracks").font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, minHeight: 105, alignment: .leading).padding(14).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18)) }.buttonStyle(.plain) } }
        if !tracks.isEmpty { Text("All Music").font(.title3.bold()); ForEach(tracks) { TrackRow(track: $0, all: tracks) } }
    }.padding(20) }.navigationBarHidden(true) } }
    private func icon(_ c: String) -> String { ["Released":"sparkles", "Unreleased":"lock.open", "Stems":"slider.horizontal.3", "Studio Sessions":"mic", "Remasters":"waveform", "Miscellaneous":"square.stack.3d.up"][c] ?? "music.note" }
}
struct CategoryView: View { let category: String; let tracks: [Track]; let all: [Track]; var body: some View { List { ForEach(tracks) { TrackRow(track: $0, all: all) } }.scrollContentBackground(.hidden).background(Color.black).navigationTitle(category) } }
struct LibraryView: View {
    let tracks: [Track]; let importAction: () -> Void
    var body: some View { NavigationStack { List { Section { Button(action: importAction) { Label("Import Music", systemImage: "plus.circle.fill").foregroundStyle(.pink) } } ; Section("Collection") { NavigationLink { TrackList(title: "All Songs", tracks: tracks) } label: { Label("All Songs · \(tracks.count)", systemImage: "music.note.list") }; NavigationLink { TrackList(title: "Albums", tracks: tracks) } label: { Label("Albums", systemImage: "square.stack") }; NavigationLink { TrackList(title: "Favourites", tracks: tracks.filter(\.favorite)) } label: { Label("Favourites", systemImage: "heart") }; NavigationLink { TrackList(title: "Recently Added", tracks: Array(tracks.prefix(30))) } label: { Label("Recently Added", systemImage: "clock") } }; Section("Personal Charts") { NavigationLink { TrackList(title: "Most Played", tracks: tracks.sorted { $0.plays > $1.plays }) } label: { Label("Most Played · All Time", systemImage: "chart.bar.fill") }; NavigationLink { TrackList(title: "Recently Played", tracks: tracks.sorted { ($0.lastPlayed ?? .distantPast) > ($1.lastPlayed ?? .distantPast) }) } label: { Label("Recently Played", systemImage: "clock.arrow.circlepath") } }; Section("Radio") { NavigationLink { RadioView(tracks: tracks) } label: { Label("Juice WRLD Radio", systemImage: "dot.radiowaves.left.and.right") } } }.scrollContentBackground(.hidden).navigationTitle("Library") } }
}
struct TrackList: View { let title: String; let tracks: [Track]; var body: some View { List { ForEach(tracks) { TrackRow(track: $0, all: tracks) } }.scrollContentBackground(.hidden).navigationTitle(title) } }
struct RadioView: View { let tracks: [Track]; @StateObject private var player = Player.shared; var body: some View { VStack(spacing: 22) { Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 66)).foregroundStyle(.pink); Text("Juice WRLD Radio").font(.largeTitle.bold()); Text("A continuous shuffle through your imported collection.").multilineTextAlignment(.center).foregroundStyle(.secondary); Button("Start Radio", systemImage: "shuffle") { guard let first = tracks.randomElement() else { return }; player.shuffle = true; player.play(first, from: tracks) }.buttonStyle(.borderedProminent).tint(.pink); if tracks.isEmpty { Text("Import music to tune in.").font(.caption).foregroundStyle(.secondary) }; Spacer() }.padding(30).padding(.top, 80).navigationTitle("Radio") } }
struct SearchView: View { let tracks: [Track]; @State private var query = ""; var results: [Track] { query.isEmpty ? [] : tracks.filter { "\($0.title) \($0.album) \($0.category) \($0.project)".localizedCaseInsensitiveContains(query) } }; var body: some View { NavigationStack { List { if query.isEmpty { ContentUnavailableView("Search your collection", systemImage: "magnifyingglass", description: Text("Find songs, projects and categories.")) } else { ForEach(results) { TrackRow(track: $0, all: tracks) } } }.scrollContentBackground(.hidden).navigationTitle("Search").searchable(text: $query, prompt: "Songs, projects, versions") } } }
struct MiniPlayer: View { @StateObject private var player = Player.shared; @State private var expanded = false; var body: some View { Button { expanded = true } label: { HStack(spacing: 10) { if let track = player.current { Artwork(track: track, size: 40); VStack(alignment: .leading) { Text(track.title).font(.subheadline.weight(.semibold)).lineLimit(1); Text(track.artist).font(.caption).foregroundStyle(.secondary) }; Spacer(); Button { player.previous() } label: { Image(systemName: "backward.fill") }; Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.fill" : "play.fill").font(.title3) }; Button { player.next() } label: { Image(systemName: "forward.fill") } }.buttonStyle(.plain).padding(9).background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 15)) }.sheet(isPresented: $expanded) { NowPlayingView().presentationDetents([.large]) } } }
}
struct NowPlayingView: View { @Environment(\.dismiss) private var dismiss; @StateObject private var player = Player.shared; @Environment(\.modelContext) private var context; var body: some View { ZStack { LinearGradient(colors: [.black, .purple.opacity(0.35), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea(); VStack(spacing: 24) { HStack { Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3) }; Spacer(); Text("NOW PLAYING").font(.caption.weight(.bold)).tracking(2); Spacer(); Menu { ForEach(player.queue) { track in Button(track.title) { player.play(track) } } } label: { Image(systemName: "list.bullet").font(.title3) } }.padding(.top, 18)
        if let track = player.current { Artwork(track: track, size:  min(UIScreen.main.bounds.width - 70, 370)).shadow(color: .purple.opacity(0.35), radius: 32, y: 12)
        HStack { VStack(alignment: .leading, spacing: 5) { Text(track.title).font(.title2.bold()).lineLimit(1); Text(track.album.isEmpty ? track.category : track.album).foregroundStyle(.secondary) }; Spacer(); Button { track.favorite.toggle() } label: { Image(systemName: track.favorite ? "heart.fill" : "heart").font(.title2).foregroundStyle(track.favorite ? .pink : .white) } }
        VStack { Slider(value: Binding(get: { player.progress }, set: { player.seek($0) }), in: 0...max(player.duration, 1)); HStack { Text(time(player.progress)); Spacer(); Text("−" + time(max(0, player.duration - player.progress))) }.font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
        HStack(spacing: 38) { Button { player.shuffle.toggle() } label: { Image(systemName: "shuffle").foregroundStyle(player.shuffle ? .pink : .white) }; Button { player.previous() } label: { Image(systemName: "backward.fill").font(.title) }; Button { player.toggle() } label: { Image(systemName: player.playing ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 68)) }; Button { player.next() } label: { Image(systemName: "forward.fill").font(.title) }; Button { player.repeatOne.toggle() } label: { Image(systemName: "repeat.1").foregroundStyle(player.repeatOne ? .pink : .white) } }.buttonStyle(.plain)
        HStack { Image(systemName: "speaker.fill"); Slider(value: .constant(0.75)); Image(systemName: "speaker.wave.3.fill") }.font(.caption).foregroundStyle(.secondary)
        } else { ContentUnavailableView("Nothing playing", systemImage: "waveform") }; Spacer(minLength: 0) }.padding(28) } }
    private func time(_ seconds: Double) -> String { guard seconds.isFinite else { return "0:00" }; return String(format: "%d:%02d", Int(seconds)/60, Int(seconds)%60) }
}







