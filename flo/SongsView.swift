//
//  SongsView.swift
//  flo
//
//  Created by rizaldy on 17/11/24.
//

import SwiftUI

struct SongsView: View {
  @EnvironmentObject private var viewModel: AlbumViewModel
  @EnvironmentObject private var downloadViewModel: DownloadViewModel
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var trackObserver = NowPlayingTrackObserver()

  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  enum SongsSortOrder: String, CaseIterable, Identifiable {
    case original = "Original"
    case title = "A–Z"
    case artist = "Artista"
    case duration = "Duración"
    var id: String { rawValue }
  }

  @State private var searchSong = ""
  @State private var displayedSongs: [Song] = []
  @State private var searchDebounceTask: Task<Void, Never>?
  @State private var downloadedMediaIds: Set<String> = []
  @State private var onlyDownloaded: Bool = false
  @State private var sortOrder: SongsSortOrder = .original

  @State private var songForNewPlaylist: Song?
  @State private var newPlaylistName = ""
  @State private var songToDelete: Song?
  @State private var songToReplace: Song?
  @State private var replaceQueryText = ""
  @State private var showDownloadAllConfirm = false
  @State private var missingSongsCount: Int = 0
  @State private var alreadyDownloadedCount: Int = 0

  private func recomputeFilteredSongs(query: String? = nil) {
    let q = (query ?? searchSong).trimmingCharacters(in: .whitespacesAndNewlines)
    var base = viewModel.songs
    if onlyDownloaded {
      base = base.filter { downloadedMediaIds.contains($0.id) }
    }
    if !q.isEmpty {
      base = base.filter { song in
        song.title.localizedCaseInsensitiveContains(q)
          || song.artist.localizedCaseInsensitiveContains(q)
          || song.albumName.localizedCaseInsensitiveContains(q)
      }
    }
    switch sortOrder {
    case .original:
      displayedSongs = base
    case .title:
      displayedSongs = base.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    case .artist:
      displayedSongs = base.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
    case .duration:
      displayedSongs = base.sorted { $0.duration > $1.duration }
    }
  }

  private func scheduleFilterUpdate(for text: String) {
    searchDebounceTask?.cancel()
    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      recomputeFilteredSongs(query: "")
      return
    }
    searchDebounceTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 120_000_000)
      guard !Task.isCancelled else { return }
      recomputeFilteredSongs(query: text)
    }
  }

  private func refreshDownloadedIds() {
    DispatchQueue.global(qos: .userInitiated).async {
      let ids = AlbumService.shared.getDownloadedMediaIdSet()
      DispatchQueue.main.async {
        downloadedMediaIds = ids
      }
    }
  }

  private func playAll(shuffled: Bool) {
    let target = displayedSongs
    guard !target.isEmpty else { return }
    OrfeoHaptics.light()
    var playlist = Playlist(name: searchSong.isEmpty ? "All Tracks" : "Búsqueda: \(searchSong)")
    playlist.songs = target
    if shuffled {
      playerViewModel.shuffleItem(item: playlist, isFromLocal: false)
    } else {
      playerViewModel.playBySong(idx: 0, item: playlist, isFromLocal: false)
    }
  }

  private func prepareMissingDownload() {
    refreshDownloadedIds()
    let missing = displayedSongs.filter { !downloadedMediaIds.contains($0.id) }
    missingSongsCount = missing.count
    alreadyDownloadedCount = displayedSongs.count - missing.count
    showDownloadAllConfirm = true
  }

  private func downloadMissingFiltered() {
    refreshDownloadedIds()
    let missing = displayedSongs.filter { !downloadedMediaIds.contains($0.id) }
    guard !missing.isEmpty else { return }
    downloadViewModel.addBatchItems(songs: missing)
    OrfeoHaptics.success()
    OrfeoToastCenter.shared.show("Descargando \(missing.count) canciones", icon: "arrow.down.circle.fill")
  }

  @ViewBuilder
  private func songActionsMenuContent(for song: Song) -> some View {
    QueueMenuButtons(
      player: playerViewModel, song: song, contextName: "Canciones",
      isFromLocal: false)

    Divider()

    Button {
      viewModel.startMix(from: song, playerViewModel: playerViewModel)
    } label: {
      Label("Hacer un Mix", systemImage: "sparkles")
    }

    Button {
      newPlaylistName = ""
      songForNewPlaylist = song
    } label: {
      Label("Crear playlist...", systemImage: "text.badge.plus")
    }

    if !viewModel.playlists.isEmpty {
      Menu {
        ForEach(viewModel.playlists, id: \.id) { pl in
          Button(pl.name) {
            viewModel.addSongToPlaylist(playlist: pl, song: song)
          }
        }
      } label: {
        Label("Agregar a playlist", systemImage: "music.note.list")
      }
    }

    Button {
      let dummyAlbum = Album(
        id: song.albumId.isEmpty ? song.id : song.albumId,
        name: song.albumName.isEmpty ? "Canciones" : song.albumName
      )
      downloadViewModel.addIndividualItem(album: dummyAlbum, song: song)
      OrfeoHaptics.success()
      OrfeoToastCenter.shared.show("Agregada a descargas", icon: "arrow.down.circle.fill")
    } label: {
      Label("Descargar", systemImage: "arrow.down.circle")
    }

    Divider()

    Button {
      replaceQueryText = "\(song.artist) - \(song.title)"
      songToReplace = song
    } label: {
      Label("Reemplazar en Odiseo...", systemImage: "arrow.triangle.2.circlepath")
    }

    Button(role: .destructive) {
      songToDelete = song
    } label: {
      Label("Eliminar del servidor", systemImage: "trash")
    }
  }

  @ViewBuilder
  private func songRow(for song: Song, idx: Int, accent: Color, surface: Color) -> some View {
    let isCurrent = trackObserver.currentSongId == song.id
    let coverPath = viewModel.getAlbumCoverArt(
      id: song.albumId, artistName: song.artist, albumName: song.albumName)
    let isDown = downloadedMediaIds.contains(song.id)
    let dlItem = downloadViewModel.downloadItem(for: song.id)

    HStack(spacing: 10) {
      OrfeoArtworkView(pathOrUrl: coverPath, size: 44, cornerRadius: 8)

      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .center, spacing: 5) {
          Text(song.title)
            .customFont(.subheadline)
            .fontWeight(.semibold)
            .foregroundColor(isCurrent ? accent : Color(red: 0.96, green: 0.94, blue: 0.89))
            .multilineTextAlignment(.leading)
            .lineLimit(1)

          if song.isExplicit {
            ExplicitBadge(size: .compact)
          }
        }

        Text(song.artist)
          .customFont(.caption1)
          .foregroundColor(Color(red: 0.57, green: 0.54, blue: 0.49))
          .lineLimit(1)
          .multilineTextAlignment(.leading)
      }

      Spacer(minLength: 6)

      TrackDownloadBadge(isDownloaded: isDown, downloadItem: dlItem, accent: accent)

      if isCurrent {
        Image(systemName: trackObserver.isPlaying ? "waveform" : "pause.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(accent)
      } else {
        Text(timeString(for: song.duration))
          .customFont(.caption2)
          .monospacedDigit()
          .foregroundColor(Color(red: 0.50, green: 0.48, blue: 0.44))
      }

      Menu {
        songActionsMenuContent(for: song)
      } label: {
        Image(systemName: "ellipsis")
          .font(.system(size: 14, weight: .semibold))
          .foregroundColor(Color(red: 0.72, green: 0.69, blue: 0.63))
          .frame(width: 30, height: 30)
          .contentShape(Rectangle())
      }
    }
    .padding(.horizontal, 10)
    .padding(.vertical, 5)
    .background(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .fill(isCurrent ? accent.opacity(0.12) : Color.clear)
    )
    .overlay(
      RoundedRectangle(cornerRadius: 10, style: .continuous)
        .stroke(isCurrent ? accent.opacity(0.26) : Color.clear, lineWidth: 0.8)
    )
    .opacity(!NetworkMonitor.shared.isServerReachable && !isDown ? 0.42 : 1.0)
    .padding(.horizontal, 6)
    .contentShape(Rectangle())
    .spotifySwipeActions(
      onQueue: {
        playerViewModel.playNext(song: song, contextName: "Canciones", isFromLocal: false)
        OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
      },
      onSecondary: {
        OrfeoFavoriteHelper.toggleFavorite(
          songId: song.id,
          title: song.title,
          currentlyStarred: song.starred
        )
      },
      secondaryIcon: "heart.fill"
    )
    .onTapGesture {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      OrfeoHaptics.light()
      var playlist = Playlist(name: searchSong.isEmpty ? "Canciones" : "Búsqueda: \(searchSong)")
      playlist.songs = displayedSongs
      playerViewModel.playBySong(idx: idx, item: playlist, isFromLocal: false)
    }
    .contextMenu {
      songActionsMenuContent(for: song)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func headerActionsBar(accent: Color, surface: Color) -> some View {
    if !displayedSongs.isEmpty {
      HStack(spacing: 8) {
        Button {
          playAll(shuffled: false)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "play.fill")
              .font(.system(size: 12, weight: .semibold))
            Text("Reproducir")
              .font(.system(size: 13, weight: .semibold))
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 8)
          .background(accent)
          .foregroundColor(Color(red: 0.06, green: 0.05, blue: 0.04))
          .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)

        Button {
          playAll(shuffled: true)
        } label: {
          HStack(spacing: 6) {
            Image(systemName: "shuffle")
              .font(.system(size: 12, weight: .semibold))
            Text("Aleatorio")
              .font(.system(size: 13, weight: .semibold))
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 8)
          .background(surface)
          .foregroundColor(accent)
          .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
              .stroke(accent.opacity(0.32), lineWidth: 1)
          )
          .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)

        Button {
          prepareMissingDownload()
        } label: {
          Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 16, weight: .semibold))
            .frame(width: 38, height: 34)
            .background(surface)
            .foregroundColor(accent)
            .overlay(
              RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(accent.opacity(0.32), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Descargar faltantes")
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 6)

      // Quick filter & sort bar
      HStack(spacing: 8) {
        Button {
          OrfeoHaptics.selection()
          onlyDownloaded.toggle()
          recomputeFilteredSongs()
        } label: {
          HStack(spacing: 5) {
            Image(systemName: onlyDownloaded ? "arrow.down.circle.fill" : "arrow.down.circle")
              .font(.system(size: 12, weight: .semibold))
            Text("Solo descargadas")
              .font(.system(size: 12, weight: .semibold))
          }
          .foregroundColor(onlyDownloaded ? .black : .white.opacity(0.8))
          .padding(.horizontal, 11)
          .padding(.vertical, 6)
          .background(Capsule().fill(onlyDownloaded ? accent : surface))
          .overlay(Capsule().stroke(onlyDownloaded ? accent : Color.white.opacity(0.14), lineWidth: 0.8))
        }
        .buttonStyle(.plain)

        Menu {
          ForEach(SongsSortOrder.allCases) { opt in
            Button {
              OrfeoHaptics.selection()
              sortOrder = opt
              recomputeFilteredSongs()
            } label: {
              if sortOrder == opt {
                Label(opt.rawValue, systemImage: "checkmark")
              } else {
                Text(opt.rawValue)
              }
            }
          }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: "arrow.up.arrow.down")
              .font(.system(size: 11, weight: .semibold))
            Text("Orden: \(sortOrder.rawValue)")
              .font(.system(size: 12, weight: .semibold))
          }
          .foregroundColor(accent)
          .padding(.horizontal, 11)
          .padding(.vertical, 6)
          .background(Capsule().fill(surface))
          .overlay(Capsule().stroke(accent.opacity(0.28), lineWidth: 0.8))
        }

        Spacer()
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 6)
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    ScrollView {
      LazyVStack(spacing: 2) {
        headerActionsBar(accent: accent, surface: surface)

        if viewModel.isLoading && displayedSongs.isEmpty {
          VStack(spacing: 4) {
            ForEach(0..<8, id: \.self) { _ in
              OrfeoSkeletonRow()
            }
          }
          .padding(.horizontal, 14)
        } else if displayedSongs.isEmpty {
          OrfeoEmptyStateView(
            icon: "music.note",
            title: searchSong.isEmpty ? "Sin canciones" : "Sin resultados",
            subtitle: searchSong.isEmpty
              ? "Desliza hacia abajo para actualizar tu catálogo desde Odiseo."
              : "No encontramos canciones para \"\(searchSong)\"."
          )
        } else {
          ForEach(Array(displayedSongs.enumerated()), id: \.element.id) { idx, song in
            songRow(for: song, idx: idx, accent: accent, surface: surface)
          }
        }
      }
      .padding(.top, 4)
      .playerBottomPadding(active: 110, inactive: 20)
      .catalystAwareNavigationTitle("Canciones")
      .onAppear {
        recomputeFilteredSongs()
        refreshDownloadedIds()
        if viewModel.playlists.isEmpty {
          viewModel.getPlaylists()
        }
      }
      .onChange(of: searchSong) { newText in
        scheduleFilterUpdate(for: newText)
      }
      .onChange(of: viewModel.songs.count) { _ in
        recomputeFilteredSongs()
      }
      .onChange(of: downloadViewModel.downloadItems.count) { _ in
        refreshDownloadedIds()
      }
      .refreshable {
        await viewModel.refreshAllSongs()
        recomputeFilteredSongs()
        refreshDownloadedIds()
      }
      .catalystAwareSearch(text: $searchSong, prompt: "Buscar canción, artista o álbum")
    }
    .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
    .alert("Nueva Playlist", isPresented: Binding(
      get: { songForNewPlaylist != nil },
      set: { if !$0 { songForNewPlaylist = nil } }
    )) {
      TextField("Nombre de la playlist", text: $newPlaylistName)
      Button("Crear") {
        if let song = songForNewPlaylist {
          viewModel.createPlaylist(name: newPlaylistName, initialSong: song)
        }
        songForNewPlaylist = nil
      }
      Button("Cancelar", role: .cancel) {
        songForNewPlaylist = nil
      }
    } message: {
      if let song = songForNewPlaylist {
        Text("Se creará con \"\(song.title)\"")
      }
    }
    .alert("Reemplazar en Odiseo", isPresented: Binding(
      get: { songToReplace != nil },
      set: { if !$0 { songToReplace = nil } }
    )) {
      TextField("Artista - Canción o enlace YouTube/Spotify", text: $replaceQueryText)
      Button("Reemplazar") {
        if let song = songToReplace {
          viewModel.requestServerReplace(song: song, query: replaceQueryText)
        }
        songToReplace = nil
      }
      Button("Cancelar", role: .cancel) {
        songToReplace = nil
      }
    } message: {
      if let song = songToReplace {
        Text("Se respaldará el archivo actual de \"\(song.title)\" y Odiseo descargará la nueva versión en FLAC.")
      }
    }
    .alert("Eliminar del servidor", isPresented: Binding(
      get: { songToDelete != nil },
      set: { if !$0 { songToDelete = nil } }
    )) {
      Button("Eliminar", role: .destructive) {
        if let song = songToDelete {
          viewModel.deleteSongFromServer(song)
        }
        songToDelete = nil
      }
      Button("Cancelar", role: .cancel) {
        songToDelete = nil
      }
    } message: {
      if let song = songToDelete {
        Text("¿Eliminar \"\(song.title)\" permanentemente del servidor?")
      }
    }
    .alert("Descargar faltantes", isPresented: $showDownloadAllConfirm) {
      if missingSongsCount > 0 {
        Button("Descargar (\(missingSongsCount))") {
          downloadMissingFiltered()
        }
      }
      Button(missingSongsCount > 0 ? "Cancelar" : "OK", role: .cancel) {}
    } message: {
      if missingSongsCount == 0 {
        Text("Todas las \(displayedSongs.count) canciones ya están descargadas en tu iPhone.")
      } else if alreadyDownloadedCount > 0 {
        Text("Ya tienes \(alreadyDownloadedCount) descargadas. Se bajarán solo las \(missingSongsCount) faltantes.")
      } else {
        Text("Se agregarán \(missingSongsCount) canciones a la cola de descargas.")
      }
    }
  }
}
