//
//  CachedSongsView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import SwiftUI

struct CachedSongsView: View {
  enum LocalSortOrder: String, CaseIterable, Identifiable {
    case title = "A–Z"
    case artist = "Artista"
    case album = "Álbum"
    case duration = "Duración"
    var id: String { rawValue }
  }

  @ObservedObject var viewModel: AlbumViewModel
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var trackObserver = NowPlayingTrackObserver()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  let songs: [Song]
  var title: String = "Cached"

  @State private var searchText: String = ""
  @State private var sortOrder: LocalSortOrder = .title
  @State private var removedIds: Set<String> = []

  private var displayedSongs: [Song] {
    var list = songs.filter { !removedIds.contains($0.id) }
    let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    if !q.isEmpty {
      list = list.filter {
        $0.title.localizedCaseInsensitiveContains(q)
          || $0.artist.localizedCaseInsensitiveContains(q)
          || $0.albumName.localizedCaseInsensitiveContains(q)
      }
    }
    switch sortOrder {
    case .title:
      return list.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    case .artist:
      return list.sorted { $0.artist.localizedCaseInsensitiveCompare($1.artist) == .orderedAscending }
    case .album:
      return list.sorted { $0.albumName.localizedCaseInsensitiveCompare($1.albumName) == .orderedAscending }
    case .duration:
      return list.sorted { $0.duration > $1.duration }
    }
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let currentSongs = displayedSongs

    VStack(spacing: 0) {
      HStack(spacing: 8) {
        InlineSearchField(text: $searchText, prompt: "Buscar en \(title)")
        Menu {
          ForEach(LocalSortOrder.allCases) { opt in
            Button {
              OrfeoHaptics.selection()
              sortOrder = opt
            } label: {
              if sortOrder == opt {
                Label(opt.rawValue, systemImage: "checkmark")
              } else {
                Text(opt.rawValue)
              }
            }
          }
        } label: {
          Image(systemName: "arrow.up.arrow.down.circle.fill")
            .font(.system(size: 22))
            .foregroundColor(accent)
        }
      }
      .padding(.horizontal, 14)
      .padding(.top, 8)
      .padding(.bottom, 4)

      ScrollView {
        LazyVStack(spacing: 4) {
          if !currentSongs.isEmpty {
            HStack(spacing: 10) {
              Button {
                OrfeoHaptics.light()
                let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: currentSongs)
                playerViewModel.playBySong(idx: 0, item: collection, isFromLocal: true)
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
                let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: currentSongs)
                playerViewModel.shuffleItem(item: collection, isFromLocal: true)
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

          if currentSongs.isEmpty {
            OrfeoEmptyStateView(
              icon: "arrow.down.circle",
              title: searchText.isEmpty ? "Sin canciones" : "Sin resultados",
              subtitle: searchText.isEmpty
                ? "Aquí aparecerán tus canciones descargadas para escuchar sin conexión."
                : "No encontramos canciones para \"\(searchText)\"."
            )
          } else {
            ForEach(Array(currentSongs.enumerated()), id: \.element.id) { idx, song in
              let isCurrent = trackObserver.currentSongId == song.id
              let coverPath = viewModel.getAlbumCoverArt(
                id: song.albumId, artistName: song.artist, albumName: song.albumName)

              HStack(spacing: 10) {
                OrfeoArtworkView(pathOrUrl: coverPath, size: 44, cornerRadius: 8)

                VStack(alignment: .leading, spacing: 2) {
                  HStack(alignment: .center, spacing: 5) {
                    Text(song.title)
                      .customFont(.subheadline)
                      .fontWeight(.semibold)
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
              .padding(.horizontal, 14)
              .padding(.vertical, 5)
              .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                  .fill(isCurrent ? accent.opacity(0.10) : Color.clear)
              )
              .contentShape(Rectangle())
              .spotifySwipeActions(
                onQueue: {
                  playerViewModel.playNext(song: song, contextName: title, isFromLocal: true)
                  OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
                }
              )
              .onTapGesture {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                OrfeoHaptics.light()
                let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: currentSongs)
                playerViewModel.playBySong(idx: idx, item: collection, isFromLocal: true)
              }
              .contextMenu {
                QueueMenuButtons(
                  player: playerViewModel, song: song, contextName: title,
                  isFromLocal: true)
                Divider()
                Button(role: .destructive) {
                  let targetId = song.mediaFileId.isEmpty ? song.id : song.mediaFileId
                  _ = AlbumService.shared.deleteLocalDownloadedSong(mediaFileId: targetId)
                  removedIds.insert(song.id)
                  OrfeoHaptics.light()
                  OrfeoToastCenter.shared.show("Descarga eliminada del iPhone", icon: "iphone.slash")
                } label: {
                  Label("Quitar descarga del iPhone", systemImage: "trash")
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
        .padding(.top, 8)
        .playerBottomPadding(active: 100, inactive: 0)
      }
    }
    .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
    .navigationTitle(title)
  }
}
