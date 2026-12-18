//
//  AlbumsView.swift
//  flo
//
//  Created by rizaldy on 26/06/24.
//

import NukeUI
import SwiftUI

struct AlbumsView: View {
  var viewModel: AlbumViewModel
  var album: Album

  var isDownloadScreen: Bool = false

  var body: some View {
    let coverPath: String = self.isDownloadScreen
      ? viewModel.getAlbumCoverArt(
        id: album.id, artistName: album.artist, albumName: album.name, albumCover: album.albumCover)
      : viewModel.getAlbumCoverArt(id: album.id, albumCover: album.albumCover)

    VStack(alignment: .leading) {
      let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
      if let request = OrfeoImagePipelineConfigurator.makeRequest(
        pathOrUrl: coverPath, pointSize: 180
      ) {
        LazyImage(request: request) { state in
          if let image = state.image {
            image
              .resizable()
              .aspectRatio(contentMode: .fill)
          } else {
            ZStack {
              Color.white.opacity(0.06)
              Image(systemName: "music.note")
                .font(.system(size: 28, weight: .medium))
                .foregroundColor(OrfeoTheme.gold.opacity(0.65))
            }
          }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(shape)
      } else {
        ZStack {
          Color.white.opacity(0.06)
          Image(systemName: "music.note")
            .font(.system(size: 28, weight: .medium))
            .foregroundColor(OrfeoTheme.gold.opacity(0.65))
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(shape)
      }

      HStack(alignment: .center, spacing: 4) {
        Text(album.name)
          .customFont(.caption1)
          .fontWeight(.bold)
          .foregroundColor(.primary)
          .truncationMode(.tail)
          .lineLimit(1)
          .multilineTextAlignment(.leading)

        if album.isExplicit {
          ExplicitBadge(size: .compact)
        }
      }
      .padding(.trailing, 20)
      .frame(maxWidth: .infinity, alignment: .leading)

      Text(album.albumArtist)
        .customFont(.caption2)
        .foregroundColor(.gray)
        .truncationMode(.tail)
        .padding(.trailing, 20)
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding()
    .padding(.bottom, 12)
    .contentShape(Rectangle())
    .clipped()
  }
}

/// Searchable wrapper for the Albums tab.
///
/// ContentView.swift owns the Albums NavigationStack and builds its tab via
/// `AlbumsGridView()`. Catalyst gets the toolbar field; iOS/iPadOS get the
/// inline field below (the drawer's `.searchable` doesn't reliably attach
/// this deep in the hierarchy) — exactly one field per platform.
/// Filtering is live on name + artist/albumArtist, case-insensitive.
struct AlbumsGridView: View {
  @EnvironmentObject var albumViewModel: AlbumViewModel
  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var pins: PinnedStore
  private let playerViewModel = PlayerViewModel.shared
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass
  @State private var searchText = ""
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  private var columns: [GridItem] {
    if horizontalSizeClass == .regular {
      #if targetEnvironment(macCatalyst)
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)
      #else
        return Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)
      #endif
    }
    return Array(repeating: GridItem(.flexible(), spacing: 10), count: 2)
  }

  private var filteredAlbums: [Album] {
    if searchText.isEmpty { return albumViewModel.albums }
    return albumViewModel.albums.filter { album in
      album.name.localizedCaseInsensitiveContains(searchText)
        || album.artist.localizedCaseInsensitiveContains(searchText)
        || album.albumArtist.localizedCaseInsensitiveContains(searchText)
    }
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        #if !targetEnvironment(macCatalyst)
          InlineSearchField(text: $searchText)
            .padding(.horizontal)
            .padding(.top, 8)
        #endif
        ScrollView {
          if albumViewModel.isLoading && filteredAlbums.isEmpty {
            LazyVGrid(columns: columns, spacing: 14) {
              ForEach(0..<8, id: \.self) { _ in
                OrfeoSkeletonCard()
              }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
          } else if filteredAlbums.isEmpty {
            OrfeoEmptyStateView(
              icon: "square.stack",
              title: searchText.isEmpty ? "Sin álbumes" : "Sin resultados",
              subtitle: searchText.isEmpty
                ? "Desliza hacia abajo para sincronizar tu biblioteca de Odiseo."
                : "No encontramos álbumes para \"\(searchText)\"."
            )
          } else {
            LazyVGrid(columns: columns, spacing: 10) {
              ForEach(filteredAlbums) { album in
                NavigationLink {
                  AlbumView(viewModel: albumViewModel)
                    .environmentObject(downloadViewModel)
                    .onAppear { albumViewModel.setActiveAlbum(album: album) }
                } label: {
                  AlbumsView(viewModel: albumViewModel, album: album)
                }
                .buttonStyle(.plain)
                .contextMenu {
                  AlbumQueueMenu(player: playerViewModel, album: album)
                  Button {
                    pins.toggle(album: album)
                  } label: {
                    Label(
                      PinnedKind.album.toggleTitle(pinned: pins.isPinned(album: album)),
                      systemImage: pins.isPinned(album: album) ? "pin.slash" : "pin")
                  }
                }
              }
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .playerBottomPadding(active: 90, inactive: 12)
          }
        }
        .refreshable {
          albumViewModel.fetchAlbums()
        }
      }
      .background(OrfeoThemeBackgroundView(style: backgroundStyle))
      .catalystAwareNavigationTitle("Álbumes")
      #if targetEnvironment(macCatalyst)
        .catalystAwareSearch(text: $searchText, prompt: "Buscar")
      #endif
      .onAppear { albumViewModel.fetchAlbums() }
    }
  }
}

struct AlbumsView_Preview: PreviewProvider {
  @StateObject static private var viewModel: AlbumViewModel = AlbumViewModel()

  static private var albumData = Album(name: "Album 1", artist: "Artist 1")

  static var previews: some View {
    AlbumsView(viewModel: viewModel, album: albumData)
  }
}
