//
//  CachedSongsView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import SwiftUI

struct CachedSongsView: View {
  @ObservedObject var viewModel: AlbumViewModel
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var trackObserver = NowPlayingTrackObserver()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  let songs: [Song]
  var title: String = "Cached"

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)

    ScrollView {
      LazyVStack(spacing: 4) {
        if !songs.isEmpty {
          HStack(spacing: 10) {
            Button {
              OrfeoHaptics.light()
              let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: songs)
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
              let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: songs)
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

        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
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
            let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: songs)
            playerViewModel.playBySong(idx: idx, item: collection, isFromLocal: true)
          }
          .contextMenu {
            QueueMenuButtons(
              player: playerViewModel, song: song, contextName: title,
              isFromLocal: true)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(.top, 8)
      .playerBottomPadding(active: 100, inactive: 0)
    }
    .navigationTitle(title)
  }
}
