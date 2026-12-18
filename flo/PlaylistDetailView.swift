//
//  PlaylistDetailView.swift
//  flo
//
//  Created by rizaldy on 16/11/24.
//

import SwiftUI

struct PlaylistCoverImageView: View {
  let pathOrUrlString: String

  var body: some View {
    OrfeoArtworkView(
      pathOrUrl: pathOrUrlString,
      size: 260,
      cornerRadius: 12,
      contentMode: .fit,
      placeholderIcon: "music.note.list",
      highPriority: true
    )
  }
}

struct PlaylistDetailView: View {
  @EnvironmentObject private var viewModel: AlbumViewModel
  @EnvironmentObject private var downloadViewModel: DownloadViewModel
  @EnvironmentObject private var pins: PinnedStore
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var trackObserver = NowPlayingTrackObserver()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  @State private var showDownloadSheet: Bool = false
  @State private var showDeleteAlbumAlert: Bool = false

  @ViewBuilder
  private func playlistSongRow(idx: Int, song: Song, accent: Color) -> some View {
    let isCurrent = trackObserver.currentSongId == song.id
    let mediaKey = song.mediaFileId.isEmpty ? song.id : song.mediaFileId
    let dlItem = downloadViewModel.downloadItem(for: mediaKey)

    HStack(alignment: .center, spacing: 10) {
      if isCurrent {
        Image(systemName: trackObserver.isPlaying ? "waveform" : "pause.fill")
          .font(.system(size: 12, weight: .semibold))
          .foregroundColor(accent)
          .frame(width: 24, alignment: .trailing)
      } else {
        Text("\(idx + 1)")
          .customFont(.caption1)
          .foregroundColor(.gray)
          .frame(width: 24, alignment: .trailing)
      }

      VStack(alignment: .leading, spacing: 2) {
        HStack(alignment: .center, spacing: 6) {
          Text(song.title)
            .fontWeight(isCurrent ? .semibold : .medium)
            .foregroundColor(isCurrent ? accent : .primary)
            .lineLimit(1)

          if song.isExplicit {
            ExplicitBadge(size: .compact)
          }
        }

        Text(song.artist)
          .customFont(.caption1)
          .foregroundColor(.gray)
          .lineLimit(1)
      }

      Spacer()

      TrackDownloadBadge(isDownloaded: !song.fileUrl.isEmpty, downloadItem: dlItem, accent: accent)

      Text(timeString(for: song.duration))
        .customFont(.caption2)
        .monospacedDigit()
        .foregroundColor(.gray)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 9)
    .background(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(isCurrent ? accent.opacity(0.10) : Color.clear)
    )
    .contentShape(Rectangle())
    .spotifySwipeActions(
      onQueue: {
        playerViewModel.playNext(
          song: song, contextName: viewModel.playlist.name,
          isFromLocal: false, isFromPlaylist: true)
        OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
      },
      onSecondary: {
        OrfeoFavoriteHelper.toggleFavorite(
          songId: song.id,
          title: song.title,
          currentlyStarred: song.starred
        )
      }
    )
    .onTapGesture {
      OrfeoHaptics.light()
      playerViewModel.playBySong(
        idx: idx, item: viewModel.playlist, isFromLocal: false)
    }
    .contextMenu {
      QueueMenuButtons(
        player: playerViewModel, song: song, contextName: viewModel.playlist.name,
        isFromLocal: false, isFromPlaylist: true)

      if !song.fileUrl.isEmpty {
        Button(role: .destructive) {
          viewModel.removeDownloadSong(
            album: viewModel.playlist, songId: song.id, isFromPlaylist: true)
          viewModel.setActivePlaylist(playlist: viewModel.playlist)
        } label: {
          Label("Quitar descarga", systemImage: "arrow.down.circle")
        }
      } else {
        Button {
          let playlist = Album.init(from: viewModel.playlist)
          viewModel.downloadPlaylist(viewModel.playlist, targetIdx: idx)
          downloadViewModel.addIndividualItem(
            album: playlist, song: viewModel.playlist.songs[idx], isFromPlaylist: true,
            playlistIndex: idx)
        } label: {
          Label("Descargar", systemImage: "arrow.down.circle")
        }
      }
    }
  }

  @ViewBuilder
  private func playlistHeader(accent: Color) -> some View {
    VStack(spacing: 4) {
      PlaylistCoverImageView(
        pathOrUrlString: viewModel.getPlaylistCoverArt(
          id: viewModel.playlist.id,
          coverArtId: viewModel.playlist.coverArtId,
          playlistName: viewModel.playlist.name
        )
      )
      .shadow(color: .black.opacity(0.45), radius: 14, x: 0, y: 6)
      .padding(.top, 10)

      Text(viewModel.playlist.name)
        .customFont(.title)
        .fontWeight(.bold)
        .multilineTextAlignment(.center)
        .padding(.top, 8)
        .padding(.bottom, 4)

      if !viewModel.playlist.comment.isEmpty {
        Text(viewModel.playlist.comment)
          .customFont(.body)
          .multilineTextAlignment(.center)
          .padding(.bottom, 6)
      }

      Text(
        "de \(viewModel.playlist.ownerName) (\(viewModel.playlist.isPublic ? "pública" : "privada"))"
      )
      .customFont(.caption1)
      .foregroundColor(.secondary)
      .multilineTextAlignment(.center)
      .padding(.bottom, 12)

      HStack(spacing: 14) {
        Button(action: {
          OrfeoHaptics.light()
          playerViewModel.playItem(
            item: viewModel.playlist,
            isFromLocal: false)
        }) {
          HStack(spacing: 6) {
            Image(systemName: "play.fill")
            Text("Reproducir")
          }
          .font(.subheadline.weight(.bold))
          .foregroundColor(.black)
          .padding(.vertical, 10)
          .padding(.horizontal, 26)
          .background(accent)
          .clipShape(Capsule())
        }
        .disabled(viewModel.playlist.songs.isEmpty)

        Button(action: {
          OrfeoHaptics.light()
          playerViewModel.shuffleItem(
            item: viewModel.playlist,
            isFromLocal: false)
        }) {
          HStack(spacing: 6) {
            Image(systemName: "shuffle")
            Text("Aleatorio")
          }
          .font(.subheadline.weight(.bold))
          .foregroundColor(accent)
          .padding(.vertical, 10)
          .padding(.horizontal, 24)
          .background(accent.opacity(0.14))
          .clipShape(Capsule())
        }
        .disabled(viewModel.playlist.songs.isEmpty)

        Button {
          let downloaded = AlbumService.shared.getDownloadedMediaIdSet()
          let missing = viewModel.playlist.songs.filter { !downloaded.contains($0.id) }
          if missing.isEmpty {
            OrfeoToastCenter.shared.show("Playlist ya descargada", icon: "checkmark.circle.fill")
          } else {
            downloadViewModel.addBatchItems(songs: missing)
            OrfeoHaptics.success()
            OrfeoToastCenter.shared.show("Descargando \(missing.count) canciones", icon: "arrow.down.circle.fill")
          }
        } label: {
          Image(systemName: "arrow.down.circle.fill")
            .font(.system(size: 19, weight: .semibold))
            .foregroundColor(accent)
            .frame(width: 40, height: 40)
            .background(accent.opacity(0.14))
            .clipShape(Circle())
        }
        .disabled(viewModel.playlist.songs.isEmpty)
      }
      .padding(.bottom, 16)
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)

    ScrollView {
      LazyVStack(spacing: 4) {
        playlistHeader(accent: accent)

        ForEach(Array(viewModel.playlist.songs.enumerated()), id: \.element.id) { idx, song in
          playlistSongRow(idx: idx, song: song, accent: accent)
        }
        .customFont(.body)
      }
      .toolbar {
        Button(action: {
          pins.toggle(playlist: viewModel.playlist)
        }) {
          Label(
            pins.isPinned(playlist: viewModel.playlist) ? "Unpin playlist" : "Pin playlist",
            systemImage: pins.isPinned(playlist: viewModel.playlist) ? "pin.fill" : "pin"
          )
        }

        DownloadButton(
          isDownloading: downloadViewModel.isDownloading(viewModel.playlist.name),
          isDownloaded: downloadViewModel.isDownloading(viewModel.playlist.name)
            ? downloadViewModel.isDownloaded(viewModel.playlist.name) : viewModel.isDownloaded,
          progress: downloadViewModel.getDownloadedTrackProgress(albumName: viewModel.playlist.name)
            / 100
        ) {
          if viewModel.isDownloaded {
            showDeleteAlbumAlert.toggle()
          } else {
            if downloadViewModel.isDownloading(viewModel.playlist.name) {
              downloadViewModel.cancelCurrentAlbumDownload(albumName: viewModel.playlist.name)
            } else {
              let playlist = Album.init(from: viewModel.playlist)

              viewModel.downloadPlaylist(viewModel.playlist)
              downloadViewModel.addItem(playlist, isFromPlaylist: true)
            }
          }
        }

        if downloadViewModel.hasDownloadQueue() {
          Button(action: {
            showDownloadSheet.toggle()
          }) {
            Label("", systemImage: "icloud.and.arrow.down")
          }
        }
      }
      .alert("'\(viewModel.playlist.name)' has been downloaded", isPresented: $showDeleteAlbumAlert)
      {
        let playlist = Album.init(from: viewModel.playlist)

        Button("Cancel", role: .cancel) {
          showDeleteAlbumAlert.toggle()
        }
        Button("Redownload Playlist") {
          viewModel.downloadPlaylist(viewModel.playlist)
          downloadViewModel.addItem(playlist, isFromPlaylist: true)
        }
        Button("Redownload Playlist (force)", role: .destructive) {
          viewModel.downloadPlaylist(viewModel.playlist)
          downloadViewModel.addItem(playlist, forceAll: true, isFromPlaylist: true)
        }
        Button("Remove Download", role: .destructive) {
          viewModel.removeDownloadedPlaylist(playlist: viewModel.playlist)
          downloadViewModel.clearCurrentAlbumDownload(albumName: viewModel.playlist.name)
        }
      }
      .sheet(isPresented: $showDownloadSheet) {
        DownloadQueueView().environmentObject(downloadViewModel)
          .onDisappear {
            viewModel.setActivePlaylist(playlist: viewModel.playlist)
          }
      }
      .onReceive(downloadViewModel.$downloadWatcher) { newValue in
        if newValue {
          viewModel.setActivePlaylist(playlist: viewModel.playlist)
          downloadViewModel.downloadWatcher = false  // uh anti pattern
        }
      }
      .playerBottomPadding(active: 100, inactive: 12)
    }
    .background(OrfeoThemeBackgroundView(style: backgroundStyle))
  }
}
