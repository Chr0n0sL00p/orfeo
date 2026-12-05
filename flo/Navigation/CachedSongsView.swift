//
//  CachedSongsView.swift
//  flo
//

import NukeUI
import SwiftUI

struct CachedSongsView: View {
  @ObservedObject var viewModel: AlbumViewModel
  @EnvironmentObject private var playerViewModel: PlayerViewModel

  let songs: [Song]
  var title: String = "Cached"

  var body: some View {
    ScrollView {
      LazyVStack(spacing: 4) {
        if !songs.isEmpty {
          HStack(spacing: 10) {
            Button {
              let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: songs)
              playerViewModel.playBySong(idx: 0, item: collection, isFromLocal: true)
            } label: {
              Label("Reproducir", systemImage: "play.fill")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.accentColor)
                .foregroundColor(.black)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
              let collection = SongCollection(id: "local-songs-\(title)", name: title, songs: songs)
              playerViewModel.shuffleItem(item: collection, isFromLocal: true)
            } label: {
              Label("Aleatorio", systemImage: "shuffle")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Color.gray.opacity(0.18))
                .foregroundColor(.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
          }
          .padding(.horizontal, 16)
          .padding(.bottom, 8)
        }

        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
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
                    Color("PlayerColor")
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

            Text(timeString(for: song.duration))
              .customFont(.caption2)
              .foregroundColor(.gray)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 5)
          .contentShape(Rectangle())
          .onTapGesture {
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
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
      .padding(
        .bottom, playerContentBottomPadding(viewModel: playerViewModel, iPhoneActive: 100, iPhoneInactive: 0))
    }
    .navigationTitle(title)
  }
}
