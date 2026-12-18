//
//  LikedSongsView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import SwiftUI

struct LikedSongsView: View {
  @EnvironmentObject private var viewModel: AlbumViewModel
  @EnvironmentObject private var downloadViewModel: DownloadViewModel
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var trackObserver = NowPlayingTrackObserver()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  @State private var searchText = ""
  @State private var downloadedIds: Set<String> = []

  private var filteredSongs: [Song] {
    if searchText.isEmpty { return viewModel.starredSongs }
    return viewModel.starredSongs.filter { song in
      song.title.localizedCaseInsensitiveContains(searchText)
        || song.artist.localizedCaseInsensitiveContains(searchText)
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)

    ScrollView {
      LazyVStack(spacing: 2) {
        if !filteredSongs.isEmpty {
          HStack(spacing: 10) {
            Button {
              OrfeoHaptics.light()
              let liked = SongCollection(id: "starred-songs", name: "Tus me gusta", songs: filteredSongs)
              playerViewModel.playBySong(idx: 0, item: liked, isFromLocal: false)
            } label: {
              Label("Reproducir", systemImage: "play.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(accent)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
              OrfeoHaptics.light()
              let liked = SongCollection(id: "starred-songs", name: "Tus me gusta", songs: filteredSongs)
              playerViewModel.shuffleItem(item: liked, isFromLocal: false)
            } label: {
              Label("Aleatorio", systemImage: "shuffle")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.gray.opacity(0.18))
                .foregroundColor(accent)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
        }

        ForEach(Array(filteredSongs.enumerated()), id: \.element.id) { idx, song in
          let isCurrent = trackObserver.currentSongId == song.id
          let coverPath = viewModel.getAlbumCoverArt(
            id: song.albumId, artistName: song.artist, albumName: song.albumName)
          let dlItem = downloadViewModel.downloadItem(for: song.id)

          HStack(spacing: 12) {
            OrfeoArtworkView(pathOrUrl: coverPath, size: 52, cornerRadius: 8)

            VStack(alignment: .leading, spacing: 3) {
              HStack(alignment: .center, spacing: 6) {
                Text(song.title)
                  .customFont(.subheadline)
                  .fontWeight(.semibold)
                  .foregroundColor(isCurrent ? accent : .primary)
                  .multilineTextAlignment(.leading)
                  .lineLimit(1)

                if song.isExplicit {
                  ExplicitBadge(size: .compact)
                }
              }

              Text(song.artist)
                .customFont(.caption1)
                .foregroundColor(.gray)
                .lineLimit(1)
                .multilineTextAlignment(.leading)
            }

            Spacer()

            TrackDownloadBadge(isDownloaded: downloadedIds.contains(song.id), downloadItem: dlItem, accent: accent)

            if isCurrent {
              Image(systemName: trackObserver.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(accent)
            } else {
              Text(timeString(for: song.duration))
                .customFont(.caption2)
                .monospacedDigit()
                .foregroundColor(.gray)
            }
          }
          .padding(.horizontal, 16)
          .padding(.vertical, 6)
          .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
              .fill(isCurrent ? accent.opacity(0.10) : Color.clear)
          )
          .contentShape(Rectangle())
          .spotifySwipeActions(
            onQueue: {
              playerViewModel.playNext(song: song, contextName: "Tus me gusta", isFromLocal: false)
              OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
            }
          )
          .onTapGesture {
            OrfeoHaptics.light()
            let liked = SongCollection(
              id: "starred-songs", name: "Tus me gusta", songs: filteredSongs)
            playerViewModel.playBySong(idx: idx, item: liked, isFromLocal: false)
          }
          .contextMenu {
            QueueMenuButtons(
              player: playerViewModel, song: song, contextName: "Tus me gusta",
              isFromLocal: false)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        if filteredSongs.isEmpty {
          OrfeoEmptyStateView(
            icon: "heart",
            title: searchText.isEmpty ? "Aún sin favoritas" : "Sin resultados",
            subtitle: searchText.isEmpty
              ? "Toca el corazón o desliza una canción a la izquierda para guardarla aquí."
              : "No encontramos favoritas para \"\(searchText)\"."
          )
        }
      }
      .padding(.top, 10)
      .playerBottomPadding(active: 100, inactive: 12)
      .catalystAwareNavigationTitle("Tus me gusta")
      .catalystAwareSearch(text: $searchText, prompt: "Buscar favoritas")
    }
    .refreshable {
      viewModel.fetchStarredSongs()
    }
    .onAppear {
      DispatchQueue.global(qos: .userInitiated).async {
        let ids = AlbumService.shared.getDownloadedMediaIdSet()
        DispatchQueue.main.async {
          downloadedIds = ids
        }
      }
      viewModel.fetchStarredSongs()
    }
    .onChange(of: downloadViewModel.downloadItems.count) { _ in
      DispatchQueue.global(qos: .userInitiated).async {
        let ids = AlbumService.shared.getDownloadedMediaIdSet()
        DispatchQueue.main.async {
          downloadedIds = ids
        }
      }
    }
  }
}
