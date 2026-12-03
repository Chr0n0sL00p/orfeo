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
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  @State private var searchSong = ""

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

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    ScrollView {
      LazyVStack(spacing: 4) {
        if !filteredSongs.isEmpty {
          HStack(spacing: 10) {
            Button {
              playAll(shuffled: false)
            } label: {
              HStack(spacing: 7) {
                Image(systemName: "play.fill")
                  .font(.system(size: 13, weight: .semibold))
                Text("Reproducir")
                  .font(.system(size: 14, weight: .semibold))
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .background(accent)
              .foregroundColor(Color(red: 0.06, green: 0.05, blue: 0.04))
              .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
              playAll(shuffled: true)
            } label: {
              HStack(spacing: 7) {
                Image(systemName: "shuffle")
                  .font(.system(size: 13, weight: .semibold))
                Text("Aleatorio")
                  .font(.system(size: 14, weight: .semibold))
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .background(surface)
              .foregroundColor(accent)
              .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .stroke(accent.opacity(0.32), lineWidth: 1)
              )
              .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 10)
        }

        ForEach(filteredSongs, id: \.id) { song in
          let isCurrent = playerViewModel.nowPlaying.id == song.id
          HStack(spacing: 12) {
            LazyImage(url: URL(string: viewModel.getAlbumCoverArt(id: song.albumId))) { state in
              if let image = state.image {
                image
                  .resizable()
                  .aspectRatio(contentMode: .fill)
                  .frame(width: 52, height: 52)
                  .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
              } else {
                ZStack {
                  surface
                  Image(systemName: "music.note")
                    .font(.system(size: 16))
                    .foregroundColor(accent.opacity(0.55))
                }
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
              }
            }

            VStack(alignment: .leading, spacing: 3) {
              HStack(alignment: .center, spacing: 6) {
                Text(song.title)
                  .customFont(.headline)
                  .foregroundColor(isCurrent ? accent : Color(red: 0.96, green: 0.94, blue: 0.89))
                  .multilineTextAlignment(.leading)
                  .lineLimit(1)

                if song.isExplicit {
                  ExplicitBadge(size: .compact)
                }
              }

              Text(song.artist)
                .customFont(.subheadline)
                .foregroundColor(Color(red: 0.57, green: 0.54, blue: 0.49))
                .lineLimit(1)
                .multilineTextAlignment(.leading)
            }

            Spacer(minLength: 8)

            if isCurrent {
              Image(systemName: playerViewModel.isPlaying ? "waveform" : "pause.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(accent)
            } else {
              Text(timeString(for: song.duration))
                .customFont(.caption1)
                .foregroundColor(Color(red: 0.50, green: 0.48, blue: 0.44))
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 7)
          .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .fill(isCurrent ? accent.opacity(0.12) : Color.clear)
          )
          .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
              .stroke(isCurrent ? accent.opacity(0.26) : Color.clear, lineWidth: 0.8)
          )
          .padding(.horizontal, 8)
          .contentShape(Rectangle())
          .onTapGesture {
            guard let selectedSongIdx = viewModel.songs.firstIndex(where: { $0.id == song.id })
            else {
              return
            }

            var playlist = Playlist(name: "\"All Tracks\"")
            playlist.songs = viewModel.songs

            playerViewModel.playBySong(
              idx: selectedSongIdx, item: playlist, isFromLocal: false
            )
          }
          .contextMenu {
            QueueMenuButtons(
              player: playerViewModel, song: song, contextName: "All Tracks",
              isFromLocal: false)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
      .padding(.top, 8)
      .padding(.bottom, playerContentBottomPadding(viewModel: playerViewModel, iPhoneActive: 130, iPhoneInactive: 24))
      .catalystAwareNavigationTitle("Songs")
      .refreshable {
        await viewModel.refreshAllSongs()
      }
      .catalystAwareSearch(text: $searchSong, prompt: "Buscar canción o artista")
    }
    .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
  }
}
