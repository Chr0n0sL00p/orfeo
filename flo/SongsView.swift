//
//  SongsView.swift
//  flo
//
//  Created by rizaldy on 17/11/24.
//

import NukeUI
import SwiftUI

struct SongsView: View {
  @EnvironmentObject private var viewModel: AlbumViewModel
  @EnvironmentObject private var playerViewModel: PlayerViewModel
  @EnvironmentObject private var downloadViewModel: DownloadViewModel
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  @State private var searchSong = ""
  @State private var songForNewPlaylist: Song?
  @State private var newPlaylistName = ""
  @State private var songToDelete: Song?
  @State private var showDownloadAllConfirm = false
  @State private var missingSongsCount: Int = 0
  @State private var alreadyDownloadedCount: Int = 0

  var filteredSongs: [Song] {
    if searchSong.isEmpty {
      return viewModel.songs
    } else {
      return viewModel.songs.filter { song in
        song.title.localizedCaseInsensitiveContains(searchSong)
          || song.artist.localizedCaseInsensitiveContains(searchSong)
      }
    }
  }

  private func playAll(shuffled: Bool) {
    guard !filteredSongs.isEmpty else { return }
    var playlist = Playlist(name: "All Tracks")
    playlist.songs = filteredSongs
    if shuffled {
      playerViewModel.shuffleItem(item: playlist, isFromLocal: false)
    } else {
      playerViewModel.playBySong(idx: 0, item: playlist, isFromLocal: false)
    }
  }

  private func prepareMissingDownload() {
    let downloadedSet = AlbumService.shared.getDownloadedMediaIdSet()
    let missing = filteredSongs.filter { !downloadedSet.contains($0.id) }
    missingSongsCount = missing.count
    alreadyDownloadedCount = filteredSongs.count - missing.count
    showDownloadAllConfirm = true
  }

  private func downloadMissingFiltered() {
    let downloadedSet = AlbumService.shared.getDownloadedMediaIdSet()
    let missing = filteredSongs.filter { !downloadedSet.contains($0.id) }
    guard !missing.isEmpty else { return }
    downloadViewModel.addBatchItems(songs: missing)
  }

  @ViewBuilder
  private func songActionsMenuContent(for song: Song) -> some View {
    QueueMenuButtons(
      player: playerViewModel, song: song, contextName: "All Tracks",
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
    } label: {
      Label("Descargar", systemImage: "arrow.down.circle")
    }

    Divider()

    Button(role: .destructive) {
      songToDelete = song
    } label: {
      Label("Eliminar del servidor", systemImage: "trash")
    }
  }

  @ViewBuilder
  private func songRow(for song: Song, accent: Color, surface: Color) -> some View {
    let isCurrent = playerViewModel.nowPlaying.id == song.id
    HStack(spacing: 10) {
      let coverPath = viewModel.getAlbumCoverArt(
        id: song.albumId, artistName: song.artist, albumName: song.albumName)
      Group {
        if let localImg = UIImage(contentsOfFile: coverPath) {
          Image(uiImage: localImg)
            .resizable()
            .aspectRatio(contentMode: .fill)
        } else {
          LazyImage(url: URL(string: coverPath)) { state in
            if let image = state.image {
              image
                .resizable()
                .aspectRatio(contentMode: .fill)
            } else {
              RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(surface)
            }
          }
        }
      }
      .frame(width: 44, height: 44)
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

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

      if isCurrent {
        Image(systemName: playerViewModel.isPlaying ? "waveform" : "pause.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(accent)
      } else {
        Text(timeString(for: song.duration))
          .customFont(.caption2)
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
    .padding(.horizontal, 6)
    .contentShape(Rectangle())
    .onTapGesture {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      guard let selectedSongIdx = viewModel.songs.firstIndex(where: { $0.id == song.id }) else {
        return
      }
      var playlist = Playlist(name: "\"All Tracks\"")
      playlist.songs = viewModel.songs
      playerViewModel.playBySong(idx: selectedSongIdx, item: playlist, isFromLocal: false)
    }
    .contextMenu {
      songActionsMenuContent(for: song)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder
  private func headerActionsBar(accent: Color, surface: Color) -> some View {
    if !filteredSongs.isEmpty {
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
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    ScrollView {
      LazyVStack(spacing: 2) {
        headerActionsBar(accent: accent, surface: surface)

        ForEach(filteredSongs, id: \.id) { song in
          songRow(for: song, accent: accent, surface: surface)
        }
      }
      .padding(.top, 4)
      .padding(.bottom, playerContentBottomPadding(viewModel: playerViewModel, iPhoneActive: 110, iPhoneInactive: 20))
      .catalystAwareNavigationTitle("Songs")
      .onAppear {
        if viewModel.playlists.isEmpty {
          viewModel.getPlaylists()
        }
      }
      .refreshable {
        await viewModel.refreshAllSongs()
      }
      .catalystAwareSearch(text: $searchSong, prompt: "Buscar canción o artista")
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
        Text("Todas las \(filteredSongs.count) canciones ya están descargadas en tu iPhone.")
      } else if alreadyDownloadedCount > 0 {
        Text("Ya tienes \(alreadyDownloadedCount) descargadas. Se bajarán solo las \(missingSongsCount) faltantes.")
      } else {
        Text("Se agregarán \(missingSongsCount) canciones a la cola de descargas.")
      }
    }
  }
}
