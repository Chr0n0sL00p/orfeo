//
//  PlaylistsView.swift
//  flo
//
//  Created by rizaldy on 16/08/26.
//

import NukeUI
import SwiftUI

struct PlaylistsView: View {
  var viewModel: AlbumViewModel
  var playlist: Playlist

  var body: some View {
    Group {
      VStack(alignment: .leading) {
        OrfeoArtworkView(
          pathOrUrl: viewModel.getPlaylistCoverArt(
            id: playlist.id, coverArtId: playlist.coverArtId, playlistName: playlist.name),
          size: 164,
          cornerRadius: 8,
          placeholderIcon: "music.note.list"
        )
        .frame(maxWidth: .infinity)

        HStack(alignment: .center, spacing: 4) {
          Text(playlist.name)
            .customFont(.caption1)
            .fontWeight(.bold)
            .foregroundColor(.primary)
            .truncationMode(.tail)
            .lineLimit(1)
            .multilineTextAlignment(.leading)

          if !playlist.isPublic {
            Image(systemName: "lock.fill")
              .font(.system(size: 10, weight: .semibold))
              .foregroundColor(.secondary)
          }
        }
        .padding(.trailing, 20)
        .frame(maxWidth: .infinity, alignment: .leading)

        Text(playlist.ownerName)
          .customFont(.caption2)
          .foregroundColor(.gray)
          .truncationMode(.tail)
          .padding(.trailing, 20)
          .lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
      }.padding()
    }
  }
}

struct PlaylistsView_Preview: PreviewProvider {
  @StateObject static private var viewModel: AlbumViewModel = AlbumViewModel()

  static private var playlistData = Playlist(name: "Playlist 1", ownerName: "Owner 1")

  static var previews: some View {
    PlaylistsView(viewModel: viewModel, playlist: playlistData)
  }
}
