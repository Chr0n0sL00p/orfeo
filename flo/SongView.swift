//
//  SongView.swift
//  flo
//
//  Created by rizaldy on 26/06/24.
//

import SwiftUI

struct SongView: View {
  @Environment(\.dismiss) private var dismiss
  @EnvironmentObject var downloadViewModel: DownloadViewModel

  @ObservedObject var viewModel: AlbumViewModel
  var playerViewModel: PlayerViewModel
  var isDownloadScreen: Bool = false

  @StateObject private var trackObserver = NowPlayingTrackObserver()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  @State private var songForNewPlaylist: Song?
  @State private var newPlaylistName = ""
  @State private var songToDelete: Song?
  @State private var songToReplace: Song?
  @State private var replaceQueryText = ""

  @ViewBuilder
  private func trackMenuContent(idx: Int, song: Song) -> some View {
    QueueMenuButtons(
      player: playerViewModel, song: song, contextName: viewModel.album.name,
      isFromLocal: viewModel.isDownloaded)

    if !viewModel.isDownloaded {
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
    }

    if !song.fileUrl.isEmpty {
      Button(role: .destructive) {
        viewModel.removeDownloadSong(album: viewModel.album, songId: song.id)
        viewModel.setActiveAlbum(album: viewModel.album)
        if isDownloadScreen {
          dismiss()
          viewModel.fetchDownloadedAlbums()
        }
      } label: {
        Label("Quitar descarga", systemImage: "arrow.down.circle")
      }
    } else {
      Button {
        viewModel.downloadAlbum(viewModel.album)
        downloadViewModel.addIndividualItem(
          album: viewModel.album, song: viewModel.album.songs[idx])
      } label: {
        Label("Descargar", systemImage: "arrow.down.circle")
      }
    }

    if !viewModel.isDownloaded {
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
  }

  @ViewBuilder
  private func songRow(idx: Int, song: Song, accent: Color) -> some View {
    let isCurrent = trackObserver.currentSongId == song.id
    let dlItem = downloadViewModel.downloadItem(for: song.id)

    HStack(alignment: .center, spacing: 8) {
      if isCurrent {
        Image(systemName: trackObserver.isPlaying ? "waveform" : "pause.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(accent)
          .frame(width: 24, alignment: .trailing)
      } else {
        Text(
          viewModel.isViewingPlaylistDownload
            ? "\(idx + 1)" : "\(song.trackNumber.description)"
        )
        .customFont(.caption1)
        .foregroundColor(.gray)
        .frame(width: 24, alignment: .trailing)
      }

      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .center, spacing: 5) {
          Text(song.title)
            .fontWeight(isCurrent ? .semibold : .medium)
            .foregroundColor(isCurrent ? accent : .primary)
            .lineLimit(1)

          if song.isExplicit {
            ExplicitBadge(size: .compact)
          }
        }

        if song.id.hasPrefix("pl:") || viewModel.album.albumArtist != viewModel.album.artist {
          Text(song.artist)
            .customFont(.caption1)
            .foregroundColor(.gray)
            .lineLimit(1)
        }
      }

      Spacer()

      TrackDownloadBadge(isDownloaded: !song.fileUrl.isEmpty, downloadItem: dlItem, accent: accent)

      Text(timeString(for: song.duration))
        .customFont(.caption2)
        .monospacedDigit()
        .foregroundColor(.gray)

      Menu {
        trackMenuContent(idx: idx, song: song)
      } label: {
        Image(systemName: "ellipsis")
          .font(.system(size: 14, weight: .semibold))
          .foregroundColor(.gray)
          .frame(width: 28, height: 28)
          .contentShape(Rectangle())
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 8)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(isCurrent ? accent.opacity(0.10) : Color.clear)
    )
    .contentShape(Rectangle())
    .spotifySwipeActions(
      onQueue: {
        playerViewModel.playNext(
          song: song, contextName: viewModel.album.name, isFromLocal: viewModel.isDownloaded)
        OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
      },
      onSecondary: viewModel.isDownloaded ? nil : {
        OrfeoFavoriteHelper.toggleFavorite(
          songId: song.id,
          title: song.title,
          currentlyStarred: song.starred
        )
      }
    )
    .onTapGesture {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      OrfeoHaptics.light()
      playerViewModel.playBySong(
        idx: idx, item: viewModel.album, isFromLocal: viewModel.isDownloaded)
    }
    .contextMenu {
      trackMenuContent(idx: idx, song: song)
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)

    LazyVStack(spacing: 2) {
      ForEach(Array(viewModel.album.songs.enumerated()), id: \.element.id) { idx, song in
        songRow(idx: idx, song: song, accent: accent)
      }
      .customFont(.body)
    }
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
  }
}

struct SongView_Previews: PreviewProvider {
  static let songs: [Song] = [
    Song(
      id: "0", title: "Song 1", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 1, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "0"),
    Song(
      id: "1", title: "Song 2", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 2, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "1"),
    Song(
      id: "2", title: "Song 3", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 3, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "2"),
    Song(
      id: "3", title: "Song 4", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 4, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "3"),
    Song(
      id: "4", title: "Song 5", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 5, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "4"),
    Song(
      id: "5", title: "Song 6", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 6, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "5"),
    Song(
      id: "6", title: "Song 7", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 7, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "6"),
    Song(
      id: "7", title: "Song 8", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 8, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "7"),
  ]

  static let album: Album = Album(
    name: "Album name", artist: "Artist name", songs: songs)

  @StateObject static var viewModel: AlbumViewModel = AlbumViewModel(album: album)
  @StateObject static var playerViewModel: PlayerViewModel = PlayerViewModel()

  static var previews: some View {
    SongView(viewModel: viewModel, playerViewModel: playerViewModel)
  }
}
