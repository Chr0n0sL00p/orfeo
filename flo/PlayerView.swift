//
//  PlayerView.swift
//  flo
//
//  Created by rizaldy on 01/06/24.
//

import MediaPlayer
import NukeUI
import SwiftUI
import UIKit

/// Apple Music-style compact system volume slider for iPhone PlayerView.
private struct OrfeoVolumeSlider: UIViewRepresentable {
  func makeUIView(context: Context) -> MPVolumeView {
    let v = MPVolumeView(frame: .zero)
    v.showsRouteButton = false
    v.tintColor = UIColor.white
    return v
  }
  func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

private struct PlayerScrubberSection: View {
  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject var tracker: PlaybackProgressTracker
  let accent: Color

  @State private var scrubbingProgress: Double? = nil
  @State private var showRemainingTime: Bool = false

  private var audioQualityBadgeText: String {
    if viewModel.isLiveRadio {
      return "EN VIVO"
    }
    let ext = (viewModel.nowPlaying.suffix ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let rawRate = Int(viewModel.nowPlaying.bitRate)
    if viewModel.isPlayFromSource {
      if ext.lowercased() == "flac" || ext.lowercased() == "alac" || ext.lowercased() == "wav" {
        return rawRate > 0 ? "\(ext.uppercased()) · LOSSLESS · \(rawRate) KBPS" : "\(ext.uppercased()) · LOSSLESS"
      }
      if !ext.isEmpty {
        return rawRate > 0 ? "\(ext.uppercased()) · \(rawRate) KBPS" : ext.uppercased()
      }
      return rawRate > 0 ? "ORIGINAL · \(rawRate) KBPS" : "ORIGINAL"
    }
    return "\(TranscodingSettings.targetFormat.uppercased()) · \(UserDefaultsManager.maxBitRate) KBPS"
  }

  private var displayedElapsed: String {
    if viewModel.isLiveRadio { return "" }
    if let p = scrubbingProgress, viewModel.nowPlaying.duration.isFinite, viewModel.nowPlaying.duration > 0 {
      return timeString(for: p * viewModel.nowPlaying.duration)
    }
    return tracker.currentTimeString
  }

  private var displayedTrailing: String {
    if viewModel.isLiveRadio { return "" }
    if showRemainingTime, viewModel.nowPlaying.duration.isFinite, viewModel.nowPlaying.duration > 0 {
      let curProg = scrubbingProgress ?? tracker.progress
      let remaining = max(0, viewModel.nowPlaying.duration * (1.0 - curProg))
      return "-\(timeString(for: remaining))"
    }
    return tracker.totalTimeString
  }

  var body: some View {
    VStack(spacing: 4) {
      if viewModel.isLiveRadio {
        GeometryReader { geometry in
          ZStack(alignment: .leading) {
            Capsule()
              .fill(Color.white.opacity(0.22))
              .frame(height: 5)
            Capsule()
              .fill(accent)
              .frame(width: geometry.size.width, height: 5)
          }
        }
        .frame(height: 28)
      } else {
        PlayerCustomSlider(
          isMediaLoading: viewModel.isMediaLoading,
          isSeeking: $tracker.isSeeking,
          value: $tracker.progress,
          accentColor: accent,
          onSeekingProgressChanged: { p in
            scrubbingProgress = p
          },
          range: 0...1
        ) { newValue in
          scrubbingProgress = nil
          viewModel.seek(to: newValue)
        }
      }

      HStack {
        Text(displayedElapsed)
          .foregroundColor(.white.opacity(0.85))
          .customFont(.caption2)
          .monospacedDigit()
          .frame(width: 58, alignment: .leading)

        Spacer()

        Text(audioQualityBadgeText)
          .font(.system(size: 9.5, weight: .bold))
          .tracking(0.5)
          .foregroundColor(viewModel.isPlayFromSource ? accent : .white.opacity(0.82))
          .padding(.horizontal, 8)
          .padding(.vertical, 3)
          .background(Color.white.opacity(0.08))
          .clipShape(Capsule())

        Spacer()

        Button {
          OrfeoHaptics.light()
          showRemainingTime.toggle()
        } label: {
          Text(displayedTrailing)
            .foregroundColor(.white.opacity(0.85))
            .customFont(.caption2)
            .monospacedDigit()
            .frame(width: 58, alignment: .trailing)
        }
        .buttonStyle(.plain)
      }
    }
  }
}

private struct PlayerSleepBadge: View {
  @ObservedObject var tracker: PlaybackProgressTracker
  let accent: Color

  var body: some View {
    if let label = tracker.sleepTimerLabel {
      HStack(spacing: 4) {
        Image(systemName: "moon.zzz.fill")
          .font(.system(size: 10, weight: .semibold))
        Text(label)
          .font(.system(size: 10.5, weight: .semibold))
          .monospacedDigit()
      }
      .foregroundColor(accent)
      .padding(.horizontal, 8)
      .padding(.vertical, 4)
      .background(accent.opacity(0.14))
      .clipShape(Capsule())
    }
  }
}

struct PlayerView: View {
  @Binding var isExpanded: Bool

  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject var albumViewModel: AlbumViewModel
  var onOpenLibraryDestination: ((LibraryDestination) -> Void)?

  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  @State private var offset = CGSize.zero
  @State private var artworkSwipeX: CGFloat = 0
  @State private var artworkSwipeHapticFired: Bool = false

  @State private var ambientPalette: AmbientPalette = .fallback
  @State private var showQueue = false
  @State private var showOptionsSheet = false
  @State private var showReplaceAlert = false
  @State private var replaceQueryText = ""
  @State private var showNewPlaylistAlert = false
  @State private var newPlaylistName = ""
  @State private var showDeleteAlert = false
  @State private var showCoverEditorSheet = false
  @State private var showConnectSheet = false
  @StateObject private var airPlayPickerRef = AirPlayPickerRef()

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  private var accent: Color {
    OrfeoTheme.accentColor(for: accentPreset)
  }

  private func refreshAmbientPalette() {
    guard isExpanded || UserDefaultsManager.playerBackground == PlayerBackground.translucent else { return }
    let coverPath = viewModel.getAlbumCoverArt()
    ArtworkColorExtractor.shared.extractPalette(for: coverPath) { palette in
      withAnimation(.easeInOut(duration: 0.55)) {
        ambientPalette = palette
      }
    }
  }

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let topSafeInset = max(proxy.safeAreaInsets.top, windowTopSafeInset)
      let bottomSafeInset = proxy.safeAreaInsets.bottom
      let dragProgress = min(max(offset.height / max(size.height * 0.45, 1), 0), 1)
      let cornerRadius: CGFloat = min(28, dragProgress * 48)
      let imageSize: CGFloat = {
        guard size.width.isFinite, size.width > 0 else { return 0 }
        if horizontalSizeClass == .regular {
          return min(400, size.width * 0.4)
        } else {
          return max(0, min(340, size.width - 40))
        }
      }()

      ZStack {
        playerBackground()

        ZStack {
          if showQueue {
            QueueView(
              player: viewModel,
              albums: albumViewModel,
              isPresented: $showQueue,
              topSafeInset: topSafeInset,
              bottomSafeInset: bottomSafeInset
            ) { destination in
              showQueue = false
              onOpenLibraryDestination?(destination)
            }
            .environmentObject(downloadViewModel)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .zIndex(1)
          }

          ZStack {
            if viewModel.isLyricsMode {
              LyricsView(
                viewModel: viewModel,
                showQueue: $showQueue,
                imageSize: imageSize,
                topSafeInset: topSafeInset,
                bottomSafeInset: bottomSafeInset
              ).transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if !viewModel.isLyricsMode {
              mainPlayerView(
                size: size,
                imageSize: imageSize,
                topSafeInset: topSafeInset,
                bottomSafeInset: bottomSafeInset
              ).transition(.opacity)
            }
          }
          .frame(maxHeight: .infinity)
          .overlay {
            if viewModel.isLyricsMode {
              Button {
                viewModel.toggleLyricsMode()
              } label: {
                EmptyView()
              }
              .keyboardShortcut(.escape, modifiers: [])
              .frame(width: 0, height: 0)
              .opacity(0)
            }
          }
          .onChange(of: viewModel.isLiveRadio) { isLive in
            if isLive {
              showQueue = false
            }
          }
        }
        .animation(.spring(response: 0.34, dampingFraction: 0.86), value: showQueue)
        .onAppear {
          if isExpanded {
            refreshAmbientPalette()
          }
          if albumViewModel.artists.isEmpty { albumViewModel.getArtists() }
          if albumViewModel.albums.isEmpty { albumViewModel.fetchAlbums() }
        }
        .onChange(of: isExpanded) { expanded in
          if expanded {
            refreshAmbientPalette()
          }
        }
        .onChange(of: viewModel.nowPlaying.id) { _ in
          if isExpanded {
            refreshAmbientPalette()
          }
        }
      }
      .clipShape(TopRoundedRectangle(cornerRadius: cornerRadius))
      .offset(y: max(0, offset.height))
      .scaleEffect(1.0 - dragProgress * 0.04, anchor: .bottom)
      .gesture(
        DragGesture(minimumDistance: 16)
          .onChanged { gesture in
            guard !viewModel.isLyricsMode, !showQueue else { return }
            let dy = gesture.translation.height
            let dx = gesture.translation.width
            if dy > 0 && abs(dy) > abs(dx) * 1.15 {
              offset = CGSize(width: 0, height: dy)
            }
          }
          .onEnded { gesture in
            let predicted = gesture.predictedEndTranslation.height
            if offset.height > 110 || predicted > 220 {
              OrfeoHaptics.light()
              withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                isExpanded = false
                offset = .zero
              }
            } else {
              withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                offset = .zero
              }
            }
          }
      )
      .foregroundColor(.white)
      .overlay(alignment: .topTrailing) {
        if !showQueue && !viewModel.isLyricsMode {
          Button {
            isExpanded = false
          } label: {
            EmptyView()
          }
          .keyboardShortcut(.escape, modifiers: [])
          .frame(width: 0, height: 0)
          .opacity(0)
        }
      }
    }
  }

  private var windowTopSafeInset: CGFloat {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)?
      .safeAreaInsets.top ?? 0
  }

  private var currentNowPlayingSong: Song? {
    guard let id = viewModel.nowPlaying.id, !id.isEmpty else { return nil }
    if let match = albumViewModel.song(withId: id) {
      return match
    }
    return Song(
      id: id,
      title: viewModel.nowPlaying.songName ?? "",
      albumId: viewModel.nowPlaying.albumId ?? "",
      albumName: viewModel.nowPlaying.albumName ?? "",
      artist: viewModel.nowPlaying.artistName ?? "",
      trackNumber: 0,
      discNumber: 0,
      bitRate: Int(viewModel.nowPlaying.bitRate),
      sampleRate: Int(viewModel.nowPlaying.sampleRate),
      suffix: viewModel.nowPlaying.suffix ?? "",
      duration: viewModel.nowPlaying.duration,
      mediaFileId: id
    )
  }

  @ViewBuilder
  private func mainPlayerView(
    size: CGSize,
    imageSize: CGFloat,
    topSafeInset: CGFloat,
    bottomSafeInset: CGFloat
  ) -> some View {
    VStack(spacing: 0) {
      // Top bar: chevron.down | context/album title | ...
      HStack {
        Button {
          OrfeoHaptics.light()
          isExpanded = false
        } label: {
          Image(systemName: "chevron.down")
            .font(.title3.weight(.semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }

        Spacer()

        VStack(spacing: 2) {
          Text("REPRODUCIENDO DESDE")
            .font(.system(size: 9.5, weight: .bold))
            .tracking(1.1)
            .foregroundColor(.white.opacity(0.6))
          Text(
            (viewModel.nowPlaying.contextName?.isEmpty == false
              ? viewModel.nowPlaying.contextName
              : viewModel.nowPlaying.albumName) ?? "Tu Biblioteca"
          )
          .font(.caption.weight(.semibold))
          .foregroundColor(.white.opacity(0.95))
          .lineLimit(1)
        }

        Spacer()

        Button {
          OrfeoHaptics.light()
          showOptionsSheet = true
        } label: {
          Image(systemName: "ellipsis")
            .font(.title3.weight(.semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .disabled(viewModel.isLiveRadio)
        .opacity(viewModel.isLiveRadio ? 0.35 : 1)
      }
      .padding(.horizontal, 18)
      .padding(.top, topSafeInset + 4)

      Spacer(minLength: 8)

      albumCoverArt(imageSize: imageSize)

      Spacer(minLength: 12)

      // Track Info Row: Left-aligned Title & Artist + Trailing Favorite button
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          nowPlayingTrackLabel
          nowPlayingArtistLabel
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
          OrfeoHaptics.selection()
          viewModel.toggleStar()
          OrfeoToastCenter.shared.show(
            viewModel.isStarred ? "Agregada a Tus me gusta" : "Quitada de Tus me gusta",
            icon: viewModel.isStarred ? "heart.fill" : "heart.slash"
          )
        } label: {
          Image(systemName: viewModel.isStarred ? "heart.fill" : "heart")
            .font(.system(size: 25, weight: .semibold))
            .foregroundColor(viewModel.isStarred ? accent : .white.opacity(0.9))
            .scaleEffect(viewModel.isStarred ? 1.08 : 1.0)
            .animation(.spring(response: 0.28, dampingFraction: 0.55), value: viewModel.isStarred)
        }
        .disabled(viewModel.isLiveRadio)
        .opacity(viewModel.isLiveRadio ? 0.4 : 1)
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 12)

      // Isolated Scrubber + Time & Quality Badge (never re-renders parent PlayerView)
      PlayerScrubberSection(
        viewModel: viewModel,
        tracker: viewModel.progressTracker,
        accent: accent
      )
      .padding(.horizontal, 24)
      .padding(.bottom, 14)

      // 5-button Playback Controls Row: Shuffle | Prev | Play Circle | Next | Repeat
      if viewModel.isLiveRadio {
        HStack {
          Spacer()
          Button {
            OrfeoHaptics.light()
            viewModel.isPlaying ? viewModel.pause() : viewModel.play()
          } label: {
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 28, weight: .bold))
              .foregroundColor(.black)
              .frame(width: 66, height: 66)
              .background(.white)
              .clipShape(Circle())
          }
          .disabled(viewModel.isMediaLoading)
          Spacer()
        }
        .padding(.bottom, 16)
      } else {
        HStack {
          Button {
            OrfeoHaptics.selection()
            viewModel.shuffleCurrentQueue()
          } label: {
            Image(systemName: "shuffle")
              .font(.title3.weight(.semibold))
              .foregroundColor(viewModel.isShuffling ? accent : .white.opacity(0.6))
          }
          .frame(width: 44, height: 44)

          Spacer()

          Button {
            OrfeoHaptics.light()
            viewModel.prevSong()
          } label: {
            Image(systemName: "backward.fill")
              .font(.title)
              .foregroundColor(.white)
          }
          .frame(width: 48, height: 48)

          Spacer()

          Button {
            OrfeoHaptics.light()
            if viewModel.isMediaFailed {
              viewModel.retryCurrentTrack()
            } else {
              viewModel.isPlaying ? viewModel.pause() : viewModel.play()
            }
          } label: {
            ZStack {
              if viewModel.isMediaLoading {
                ProgressView()
                  .progressViewStyle(CircularProgressViewStyle(tint: .black))
                  .scaleEffect(1.05)
              } else if viewModel.isMediaFailed {
                Image(systemName: "arrow.clockwise")
                  .font(.system(size: 24, weight: .bold))
                  .foregroundColor(.black)
              } else {
                Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                  .font(.system(size: 28, weight: .bold))
                  .foregroundColor(.black)
              }
            }
            .frame(width: 66, height: 66)
            .background(viewModel.isMediaFailed ? Color.orange : .white)
            .clipShape(Circle())
            .scaleEffect(viewModel.isPlaying ? 1.0 : 0.96)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: viewModel.isPlaying)
          }
          .disabled(viewModel.isMediaLoading)

          Spacer()

          Button {
            OrfeoHaptics.light()
            viewModel.nextSong()
          } label: {
            Image(systemName: "forward.fill")
              .font(.title)
              .foregroundColor(.white)
          }
          .frame(width: 48, height: 48)

          Spacer()

          Button {
            OrfeoHaptics.selection()
            viewModel.setPlaybackMode()
          } label: {
            Image(systemName: viewModel.playbackMode == PlaybackMode.repeatOnce ? "repeat.1" : "repeat")
              .font(.title3.weight(.semibold))
              .foregroundColor(
                viewModel.playbackMode == PlaybackMode.defaultPlayback ? .white.opacity(0.6) : accent
              )
          }
          .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 10)
      }

      // Apple Music-style integrated system volume slider
      HStack(spacing: 10) {
        Image(systemName: "speaker.fill")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(.white.opacity(0.5))
        OrfeoVolumeSlider()
          .frame(height: 22)
        Image(systemName: "speaker.wave.3.fill")
          .font(.system(size: 11, weight: .semibold))
          .foregroundColor(.white.opacity(0.5))
      }
      .padding(.horizontal, 26)
      .padding(.bottom, 8)

      // Bottom Utility Bar: AirPlay + Sleep Timer / Speed | Lyrics + Queue
      bottomControlBar(showQueue: $showQueue)
        .padding(.horizontal, 20)
        .padding(.bottom, max(bottomSafeInset, 14))
    }
    .frame(maxWidth: horizontalSizeClass == .regular ? 500 : .infinity)
    .frame(maxWidth: .infinity, alignment: .center)
    .frame(minWidth: 0)
    .sheet(isPresented: $showOptionsSheet) {
      optionsSheetView
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .alert("Nueva Playlist", isPresented: $showNewPlaylistAlert) {
      TextField("Nombre de la playlist", text: $newPlaylistName)
      Button("Crear") {
        if let song = currentNowPlayingSong {
          albumViewModel.createPlaylist(name: newPlaylistName, initialSong: song)
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let song = currentNowPlayingSong {
        Text("Se creará con \"\(song.title)\"")
      }
    }
    .alert("Eliminar del servidor", isPresented: $showDeleteAlert) {
      Button("Eliminar", role: .destructive) {
        if let song = currentNowPlayingSong {
          albumViewModel.deleteSongFromServer(song)
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let song = currentNowPlayingSong {
        Text("¿Eliminar \"\(song.title)\" permanentemente del servidor?")
      }
    }
    .alert("Reemplazar en Odiseo", isPresented: $showReplaceAlert) {
      TextField("Artista - Canción o enlace YouTube/Spotify", text: $replaceQueryText)
      Button("Reemplazar") {
        if let song = currentNowPlayingSong {
          albumViewModel.requestServerReplace(song: song, query: replaceQueryText)
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let song = currentNowPlayingSong {
        Text("Se respaldará el archivo actual de \"\(song.title)\" y Odiseo descargará la nueva versión en FLAC.")
      }
    }
    .sheet(isPresented: $showCoverEditorSheet) {
      if let song = currentNowPlayingSong {
        OrfeoCoverEditorSheet(song: song, accent: accent) {
          CoverArtCacheManager.shared.clearCache()
          refreshAmbientPalette()
        }
      }
    }
    .sheet(isPresented: $showConnectSheet) {
      OrfeoConnectSheet(
        currentSong: currentNowPlayingSong,
        currentPosition: viewModel.progressTracker.progress * max(0, viewModel.nowPlaying.duration),
        isPlaying: viewModel.isPlaying,
        accent: accent,
        onPullFromDevice: { device in
          guard !device.songId.isEmpty else { return }
          let song = Song(
            id: device.songId,
            title: device.title.isEmpty ? "Pista" : device.title,
            albumId: "",
            albumName: "",
            artist: device.artist.isEmpty ? "Artista" : device.artist,
            trackNumber: 0,
            discNumber: 0,
            bitRate: 0,
            sampleRate: 0,
            suffix: "flac",
            duration: device.duration,
            mediaFileId: device.songId
          )
          let col = SongCollection(id: "connect-handoff", name: device.name, songs: [song])
          viewModel.playBySong(idx: 0, item: col, isFromLocal: false)
          if device.duration > 1 && device.position > 1 {
            let targetFrac = min(0.98, max(0.0, device.position / device.duration))
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
              viewModel.seek(to: targetFrac)
            }
          }
          AlbumService.shared.sendConnectCommand(target: device.device, action: "pause")
          OrfeoToastCenter.shared.show("Transferido desde \(device.name)", icon: "iphone.and.arrow.forward")
        },
        onPushToDevice: { device in
          guard let song = currentNowPlayingSong else { return }
          let sid = song.mediaFileId.isEmpty ? song.id : song.mediaFileId
          let pos = viewModel.progressTracker.progress * max(0, viewModel.nowPlaying.duration)
          AlbumService.shared.sendConnectCommand(
            target: device.device,
            action: "transfer",
            songId: sid,
            position: pos
          ) { ok in
            DispatchQueue.main.async {
              if ok {
                viewModel.pause()
                OrfeoToastCenter.shared.show("Enviado a \(device.name)", icon: "desktopcomputer")
              }
            }
          }
        }
      )
    }
  }

  @ViewBuilder
  private var optionsSheetView: some View {
    NavigationStack {
      List {
        Section {
          HStack(spacing: 12) {
            OrfeoArtworkView(pathOrUrl: viewModel.getAlbumCoverArt(), size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
              Text(viewModel.nowPlaying.songName ?? "")
                .font(.headline)
                .lineLimit(1)
              Text("\(viewModel.nowPlaying.artistName ?? "") · \(viewModel.nowPlaying.albumName ?? "")")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            }
          }
          .listRowBackground(Color.clear)
        }

        Section("Acciones") {
          Button {
            showOptionsSheet = false
            viewModel.toggleLyricsMode()
          } label: {
            Label("Letras sincronizadas", systemImage: "quote.bubble")
          }
          .disabled(viewModel.isLiveRadio || (viewModel.lyrics.isEmpty && viewModel.lyricsError != nil))

          Button {
            viewModel.toggleStar()
            showOptionsSheet = false
          } label: {
            Label(
              viewModel.isStarred ? "Quitar de Tus me gusta" : "Agregar a Tus me gusta",
              systemImage: viewModel.isStarred ? "heart.fill" : "heart"
            )
          }

          if let song = currentNowPlayingSong {
            Button {
              showOptionsSheet = false
              OrfeoHaptics.light()
              viewModel.appendToQueue(song: song, contextName: viewModel.nowPlaying.albumName ?? "Cola")
              OrfeoToastCenter.shared.show("Agregada a la cola", icon: "text.badge.plus")
            } label: {
              Label("Agregar a la cola", systemImage: "text.badge.plus")
            }

            Button {
              showOptionsSheet = false
              albumViewModel.startMix(from: song, playerViewModel: viewModel)
            } label: {
              Label("Hacer un Mix", systemImage: "sparkles")
            }

            Button {
              showOptionsSheet = false
              let dummyAlbum = Album(
                id: song.albumId.isEmpty ? song.id : song.albumId,
                name: song.albumName.isEmpty ? "Canciones" : song.albumName
              )
              downloadViewModel.addIndividualItem(album: dummyAlbum, song: song)
              OrfeoHaptics.success()
              OrfeoToastCenter.shared.show("Descarga iniciada", icon: "arrow.down.circle.fill")
            } label: {
              Label("Descargar canción", systemImage: "arrow.down.circle")
            }

            Button {
              showOptionsSheet = false
              newPlaylistName = ""
              showNewPlaylistAlert = true
            } label: {
              Label("Crear playlist...", systemImage: "text.badge.plus")
            }

            if !albumViewModel.playlists.isEmpty {
              Menu {
                ForEach(albumViewModel.playlists, id: \.id) { pl in
                  Button(pl.name) {
                    albumViewModel.addSongToPlaylist(playlist: pl, song: song)
                    showOptionsSheet = false
                  }
                }
              } label: {
                Label("Agregar a playlist", systemImage: "plus.circle")
              }
            }
          }

          if let album = albumViewModel.albumForNavigation(
            id: viewModel.nowPlaying.albumId ?? "",
            name: viewModel.nowPlaying.albumName ?? "",
            artist: viewModel.nowPlaying.artistName ?? ""
          ) {
            Button {
              showOptionsSheet = false
              onOpenLibraryDestination?(.album(id: album.id, name: album.name, artist: album.albumArtist))
            } label: {
              Label("Ir al álbum", systemImage: "square.grid.2x2")
            }
          }

          if let artist = albumViewModel.artistForNavigation(name: viewModel.nowPlaying.artistName ?? "") {
            Button {
              showOptionsSheet = false
              onOpenLibraryDestination?(.artist(id: artist.id, name: artist.name))
            } label: {
              Label("Ir al artista", systemImage: "music.mic")
            }
          }

          Button {
            showOptionsSheet = false
            showQueue = true
          } label: {
            Label("Ver cola de reproducción", systemImage: "list.bullet")
          }
        }

        Section("Temporizador y Velocidad") {
          Menu {
            ForEach([5, 15, 30, 45, 60], id: \.self) { mins in
              Button("\(mins) minutos") {
                viewModel.setSleepTimer(minutes: mins)
              }
            }
            Button("Fin de la pista actual") {
              viewModel.setSleepTimerEndOfTrack()
            }
            if viewModel.progressTracker.sleepTimerLabel != nil {
              Divider()
              Button("Desactivar temporizador", role: .destructive) {
                viewModel.cancelSleepTimer()
              }
            }
          } label: {
            HStack {
              Label("Temporizador de apagado", systemImage: "moon.zzz")
              Spacer()
              if let label = viewModel.progressTracker.sleepTimerLabel {
                Text(label)
                  .font(.caption.weight(.semibold))
                  .foregroundColor(accent)
              }
            }
          }

          Menu {
            ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { speed in
              Button {
                viewModel.setPlaybackSpeed(Float(speed))
              } label: {
                if abs(Double(viewModel.playbackSpeed) - speed) < 0.01 {
                  Label("\(String(format: "%.2g", speed))x", systemImage: "checkmark")
                } else {
                  Text("\(String(format: "%.2g", speed))x")
                }
              }
            }
          } label: {
            HStack {
              Label("Velocidad de reproducción", systemImage: "gauge.with.dots.needle.67percent")
              Spacer()
              Text("\(String(format: "%.2g", Double(viewModel.playbackSpeed)))x")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary)
            }
          }

          ShareLink(
            item: "\(viewModel.nowPlaying.songName ?? "Orfeo") — \(viewModel.nowPlaying.artistName ?? "")"
          ) {
            Label("Compartir canción", systemImage: "square.and.arrow.up")
          }
        }

        if let song = currentNowPlayingSong {
          Section("Odiseo") {
            Button {
              showOptionsSheet = false
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showCoverEditorSheet = true
              }
            } label: {
              Label("Cambiar carátula / Editar info", systemImage: "photo.badge.checkmark")
            }

            Button {
              showOptionsSheet = false
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                showConnectSheet = true
              }
            } label: {
              Label("Orfeo Connect (PC Ryzen)", systemImage: "hifispeaker.2")
            }

            Button {
              showOptionsSheet = false
              replaceQueryText = "\(song.artist) - \(song.title)"
              showReplaceAlert = true
            } label: {
              Label("Reemplazar en Odiseo...", systemImage: "arrow.triangle.2.circlepath")
            }

            Button(role: .destructive) {
              showOptionsSheet = false
              showDeleteAlert = true
            } label: {
              Label("Eliminar del servidor", systemImage: "trash")
            }
          }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  @ViewBuilder
  private func bottomControlBar(showQueue: Binding<Bool>) -> some View {
    let isLyricsDisabled =
      viewModel.isLiveRadio || (viewModel.lyrics.isEmpty && (viewModel.lyricsError != nil))
    let isQueueDisabled = viewModel.isLiveRadio

    HStack(spacing: 14) {
      HStack(spacing: 6) {
        AirPlayRoutePicker(
          tintColor: UIColor.white,
          activeTintColor: UIColor.white,
          pickerRef: airPlayPickerRef
        )
        .frame(width: 32, height: 32)
        .background {
          if viewModel.externalOutputName != nil {
            AirPlayActiveCircle()
          }
        }

        if let outputName = viewModel.externalOutputName {
          Button {
            airPlayPickerRef.presentPicker()
          } label: {
            Text(outputName)
              .foregroundColor(.white.opacity(0.9))
              .customFont(.caption2)
              .fontWeight(.semibold)
              .lineLimit(1)
          }
          .buttonStyle(.plain)
        }

        Button {
          OrfeoHaptics.light()
          showConnectSheet = true
        } label: {
          Image(systemName: "desktopcomputer")
            .font(.system(size: 16, weight: .semibold))
            .foregroundColor(.white.opacity(0.85))
            .frame(width: 30, height: 30)
        }
        .buttonStyle(.plain)
      }

      PlayerSleepBadge(tracker: viewModel.progressTracker, accent: accent)

      if abs(viewModel.playbackSpeed - 1.0) > 0.01 {
        Text("\(String(format: "%.2g", Double(viewModel.playbackSpeed)))x")
          .font(.system(size: 10.5, weight: .bold))
          .foregroundColor(accent)
          .padding(.horizontal, 7)
          .padding(.vertical, 3)
          .background(accent.opacity(0.14))
          .clipShape(Capsule())
      }

      Spacer()

      Menu {
        ForEach([15, 30, 45, 60], id: \.self) { mins in
          Button("\(mins) min") { viewModel.setSleepTimer(minutes: mins) }
        }
        Button("Fin de pista") { viewModel.setSleepTimerEndOfTrack() }
        if viewModel.progressTracker.sleepTimerLabel != nil {
          Divider()
          Button("Desactivar", role: .destructive) { viewModel.cancelSleepTimer() }
        }
      } label: {
        Image(systemName: viewModel.progressTracker.sleepTimerLabel != nil ? "moon.zzz.fill" : "moon.zzz")
          .font(.system(size: 17, weight: .semibold))
          .foregroundColor(viewModel.progressTracker.sleepTimerLabel != nil ? accent : .white.opacity(0.8))
      }
      .frame(width: 34, height: 40)

      Button {
        OrfeoHaptics.light()
        viewModel.toggleLyricsMode()
      } label: {
        Image(systemName: "quote.bubble")
          .font(.title3)
          .foregroundColor(isLyricsDisabled ? .white.opacity(0.38) : .white)
      }
      .disabled(isLyricsDisabled)
      .frame(width: 38, height: 40)

      Button {
        if !isQueueDisabled {
          OrfeoHaptics.light()
          showQueue.wrappedValue.toggle()
        }
      } label: {
        Image(systemName: "list.bullet")
          .font(.title3)
          .foregroundColor(.white)
      }
      .disabled(isQueueDisabled)
      .opacity(isQueueDisabled ? 0.38 : 1)
      .frame(width: 38, height: 40)
    }
    .frame(height: 40)
  }

  @ViewBuilder
  private func playerBackground() -> some View {
    ZStack {
      if UserDefaultsManager.playerBackground == PlayerBackground.translucent {
        LinearGradient(
          colors: [
            ambientPalette.primary,
            ambientPalette.secondary,
            Color(red: 0.025, green: 0.025, blue: 0.035),
          ],
          startPoint: .topLeading,
          endPoint: .bottomTrailing
        )
        RadialGradient(
          colors: [ambientPalette.primary.opacity(0.45), Color.clear],
          center: .top,
          startRadius: 20,
          endRadius: 420
        )
      } else {
        Rectangle().fill(Color("PlayerColor"))
      }
    }
    .environment(\.colorScheme, .dark)
    .ignoresSafeArea()
  }

  private var canNavigateNowPlayingAlbum: Bool {
    !viewModel.isLiveRadio
  }

  @ViewBuilder
  private var nowPlayingTrackLabel: some View {
    let songName = viewModel.nowPlaying.songName ?? ""
    let album = albumViewModel.albumForNavigation(
      id: viewModel.nowPlaying.albumId ?? "",
      name: viewModel.nowPlaying.albumName ?? "",
      artist: viewModel.nowPlaying.artistName ?? ""
    )

    let titleLabel = HStack(alignment: .center, spacing: 8) {
      OrfeoMarqueeText(
        text: songName,
        font: .system(size: 20, weight: .bold),
        color: .white
      )
      .frame(height: 26)

      if ExplicitStatus(from: viewModel.nowPlaying.explicitStatus).isExplicit {
        ExplicitBadge(tint: .white.opacity(0.85))
      }
    }

    if canNavigateNowPlayingAlbum, let album, !songName.isEmpty {
      Button {
        onOpenLibraryDestination?(
          .album(id: album.id, name: album.name, artist: album.albumArtist)
        )
      } label: {
        titleLabel
      }
      .buttonStyle(.plain)
    } else {
      titleLabel
    }
  }

  @ViewBuilder
  private var nowPlayingArtistLabel: some View {
    let artistName = viewModel.nowPlaying.artistName ?? ""
    let artist = albumViewModel.artistForNavigation(name: artistName)

    if let artist, !artistName.isEmpty, !viewModel.isLiveRadio {
      Button {
        onOpenLibraryDestination?(.artist(id: artist.id, name: artist.name))
      } label: {
        Text(artistName)
          .foregroundColor(.white.opacity(0.8))
          .customFont(.body)
          .multilineTextAlignment(.leading)
          .lineLimit(1)
      }
      .buttonStyle(.plain)
    } else {
      Text(artistName)
        .foregroundColor(.white.opacity(0.8))
        .customFont(.body)
        .multilineTextAlignment(.leading)
        .lineLimit(1)
    }
  }

  @ViewBuilder
  private func albumCoverArt(imageSize: CGFloat) -> some View {
    OrfeoArtworkView(
      pathOrUrl: viewModel.getAlbumCoverArt(),
      size: imageSize,
      cornerRadius: 16,
      contentMode: .fit,
      highPriority: true
    )
    .scaleEffect(viewModel.isPlaying ? 1.0 : 0.91)
    .shadow(color: .black.opacity(viewModel.isPlaying ? 0.55 : 0.3), radius: viewModel.isPlaying ? 26 : 12, x: 0, y: 12)
    .offset(x: artworkSwipeX)
    .rotation3DEffect(
      .degrees(Double(artworkSwipeX) * 0.04),
      axis: (x: 0, y: 1, z: 0)
    )
    .animation(.spring(response: 0.38, dampingFraction: 0.76), value: viewModel.isPlaying)
    .gesture(
      DragGesture(minimumDistance: 18)
        .onChanged { gesture in
          let dx = gesture.translation.width
          let dy = gesture.translation.height
          guard !viewModel.isLiveRadio, abs(dx) > abs(dy) * 1.3 else { return }
          let damped = min(max(dx * 0.55, -110), 110)
          artworkSwipeX = damped
          if abs(damped) >= 48 && !artworkSwipeHapticFired {
            artworkSwipeHapticFired = true
            OrfeoHaptics.light()
          } else if abs(damped) < 42 && artworkSwipeHapticFired {
            artworkSwipeHapticFired = false
          }
        }
        .onEnded { gesture in
          let dx = gesture.translation.width
          let dy = gesture.translation.height
          let currentX = artworkSwipeX
          artworkSwipeHapticFired = false
          withAnimation(.spring(response: 0.32, dampingFraction: 0.8)) {
            artworkSwipeX = 0
          }
          if !viewModel.isLiveRadio, abs(dx) > abs(dy) * 1.3, abs(currentX) >= 46 {
            if dx < 0 {
              viewModel.nextSong()
            } else {
              viewModel.prevSong()
            }
          }
        }
    )
  }
}

// MARK: - Orfeo Cover & Metadata Editor Sheet
private struct OrfeoCoverEditorSheet: View {
  let song: Song
  let accent: Color
  let onApplied: () -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var editTitle: String
  @State private var editArtist: String
  @State private var editAlbum: String
  @State private var options: [AlbumService.OrfeoCoverOption] = []
  @State private var selectedCoverURL: String = ""
  @State private var isLoading = true
  @State private var isApplying = false

  init(song: Song, accent: Color, onApplied: @escaping () -> Void) {
    self.song = song
    self.accent = accent
    self.onApplied = onApplied
    _editTitle = State(initialValue: song.title)
    _editArtist = State(initialValue: song.artist)
    _editAlbum = State(initialValue: song.albumName)
  }

  private func searchCovers() {
    isLoading = true
    AlbumService.shared.searchOfficialCovers(
      artist: editArtist, title: editTitle, album: editAlbum
    ) { res in
      DispatchQueue.main.async {
        options = res
        isLoading = false
      }
    }
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Metadatos en Odiseo") {
          TextField("Título", text: $editTitle)
          TextField("Artista", text: $editArtist)
          TextField("Álbum", text: $editAlbum)
          Button {
            searchCovers()
          } label: {
            Label("Volver a buscar carátulas oficiales", systemImage: "magnifyingglass")
              .foregroundColor(accent)
          }
        }

        Section("Carátulas oficiales (Apple Music / Deezer)") {
          if isLoading {
            HStack {
              Spacer()
              ProgressView("Buscando carátulas 1000×1000...")
              Spacer()
            }
            .padding(.vertical, 16)
          } else if options.isEmpty {
            Text("No se encontraron coincidencias. Prueba ajustar el título o artista arriba.")
              .font(.caption)
              .foregroundColor(.secondary)
          } else {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
              ForEach(options) { opt in
                let isSel = selectedCoverURL == opt.coverURL
                Button {
                  OrfeoHaptics.light()
                  selectedCoverURL = isSel ? "" : opt.coverURL
                } label: {
                  VStack(alignment: .leading, spacing: 5) {
                    AsyncImage(url: URL(string: opt.coverURL)) { phase in
                      switch phase {
                      case .success(let image):
                        image.resizable().aspectRatio(1, contentMode: .fill)
                      default:
                        Color.white.opacity(0.08).aspectRatio(1, contentMode: .fill)
                      }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                      RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(isSel ? accent : Color.clear, lineWidth: 3)
                    )
                    Text(opt.source)
                      .font(.caption2.weight(.bold))
                      .foregroundColor(isSel ? accent : .secondary)
                    Text(opt.album.isEmpty ? opt.title : opt.album)
                      .font(.caption2)
                      .foregroundColor(.primary)
                      .lineLimit(1)
                  }
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.vertical, 4)
          }
        }
      }
      .navigationTitle("Editar en Odiseo")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cerrar") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button {
            isApplying = true
            let sid = song.mediaFileId.isEmpty ? song.id : song.mediaFileId
            AlbumService.shared.applyOfficialCoverOrTags(
              songId: sid,
              coverURL: selectedCoverURL,
              title: editTitle,
              artist: editArtist,
              album: editAlbum
            ) { ok, msg in
              DispatchQueue.main.async {
                isApplying = false
                if ok {
                  onApplied()
                  OrfeoToastCenter.shared.show(msg, icon: "checkmark.circle.fill")
                  dismiss()
                } else {
                  OrfeoToastCenter.shared.show(msg, icon: "exclamationmark.triangle")
                }
              }
            }
          } label: {
            if isApplying {
              ProgressView()
            } else {
              Text("Guardar").fontWeight(.bold)
            }
          }
          .disabled(isApplying)
        }
      }
      .onAppear {
        searchCovers()
      }
    }
  }
}

// MARK: - Orfeo Connect Sheet (iPhone <-> PC Ryzen Handoff)
private struct OrfeoConnectSheet: View {
  let currentSong: Song?
  let currentPosition: Double
  let isPlaying: Bool
  let accent: Color
  let onPullFromDevice: (AlbumService.OrfeoConnectDevice) -> Void
  let onPushToDevice: (AlbumService.OrfeoConnectDevice) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var devices: [AlbumService.OrfeoConnectDevice] = []
  @State private var isLoading = true

  private func refresh() {
    isLoading = true
    AlbumService.shared.fetchConnectDevices { list in
      DispatchQueue.main.async {
        devices = list.filter { $0.device != "iphone" }
        isLoading = false
      }
    }
  }

  var body: some View {
    NavigationStack {
      List {
        Section {
          HStack(spacing: 12) {
            Image(systemName: "iphone")
              .font(.title2)
              .foregroundColor(accent)
            VStack(alignment: .leading, spacing: 2) {
              Text("Este iPhone")
                .font(.headline)
              if let s = currentSong {
                Text("\(s.title) — \(s.artist)")
                  .font(.caption)
                  .foregroundColor(.secondary)
                  .lineLimit(1)
              } else {
                Text("Sin reproducción activa")
                  .font(.caption)
                  .foregroundColor(.secondary)
              }
            }
          }
        } header: {
          Text("Dispositivo actual")
        }

        Section("Otros dispositivos en Tailscale") {
          if isLoading {
            HStack {
              Spacer()
              ProgressView("Buscando PC Ryzen...")
              Spacer()
            }
          } else if devices.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
              Label("No se detectó Orfeo Desktop abierto", systemImage: "desktopcomputer.trianglebadge.exclamationmark")
                .font(.subheadline.weight(.semibold))
              Text("Abre Orfeo en tu PC Ryzen (Snow) para controlar su reproducción o transferir música al instante.")
                .font(.caption)
                .foregroundColor(.secondary)
            }
            .padding(.vertical, 6)
          } else {
            ForEach(devices) { dev in
              VStack(alignment: .leading, spacing: 10) {
                HStack {
                  Image(systemName: "desktopcomputer")
                    .font(.title3)
                    .foregroundColor(accent)
                  VStack(alignment: .leading, spacing: 2) {
                    Text(dev.name)
                      .font(.subheadline.weight(.bold))
                    Text(dev.title.isEmpty ? "En espera" : "\(dev.title) — \(dev.artist)")
                      .font(.caption)
                      .foregroundColor(.secondary)
                      .lineLimit(1)
                  }
                  Spacer()
                  Circle()
                    .fill(dev.isPlaying ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                }

                HStack(spacing: 16) {
                  Button {
                    AlbumService.shared.sendConnectCommand(target: dev.device, action: "prev")
                  } label: {
                    Image(systemName: "backward.fill")
                  }
                  Button {
                    AlbumService.shared.sendConnectCommand(target: dev.device, action: "toggle")
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { refresh() }
                  } label: {
                    Image(systemName: dev.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                      .font(.title2)
                      .foregroundColor(accent)
                  }
                  Button {
                    AlbumService.shared.sendConnectCommand(target: dev.device, action: "next")
                  } label: {
                    Image(systemName: "forward.fill")
                  }
                  Spacer()
                  if currentSong != nil {
                    Button {
                      onPushToDevice(dev)
                      dismiss()
                    } label: {
                      Text("Enviar aquí")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(accent))
                    }
                    .buttonStyle(.plain)
                  }
                  if !dev.songId.isEmpty {
                    Button {
                      onPullFromDevice(dev)
                      dismiss()
                    } label: {
                      Text("Traer al iPhone")
                        .font(.caption.weight(.bold))
                        .foregroundColor(accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Capsule().stroke(accent, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                  }
                }
                .buttonStyle(.borderless)
              }
              .padding(.vertical, 4)
            }
          }
        }
      }
      .navigationTitle("Orfeo Connect")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cerrar") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
          Button { refresh() } label: {
            Image(systemName: "arrow.clockwise")
          }
        }
      }
      .onAppear {
        refresh()
      }
    }
  }
}

struct PlayerView_previews: PreviewProvider {
  @StateObject static var viewModel = PlayerViewModel()
  @StateObject static var albumViewModel = AlbumViewModel()
  @StateObject static var downloadViewModel = DownloadViewModel()
  @State static var isExpanded: Bool = true

  static var previews: some View {
    PlayerView(isExpanded: $isExpanded, viewModel: viewModel, albumViewModel: albumViewModel)
      .environmentObject(downloadViewModel)
  }
}

/// A shape that rounds only the top-left and top-right corners,
/// leaving the bottom edges straight so the background extends
/// fully into the bottom safe area.
struct TopRoundedRectangle: Shape {
  var cornerRadius: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cornerRadius))
    path.addQuadCurve(
      to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY),
      control: CGPoint(x: rect.minX, y: rect.minY)
    )
    path.addLine(to: CGPoint(x: rect.maxX - cornerRadius, y: rect.minY))
    path.addQuadCurve(
      to: CGPoint(x: rect.maxX, y: rect.minY + cornerRadius),
      control: CGPoint(x: rect.maxX, y: rect.minY)
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}
