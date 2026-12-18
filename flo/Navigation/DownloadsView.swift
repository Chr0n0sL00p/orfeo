//
//  DownloadsView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import SwiftUI

struct DownloadsView: View {
  @State private var searchAlbum = ""
  @State private var cachedSongs: [Song] = []
  @State private var downloadedSongs: [Song] = []
  @State private var showQueueSheet = false

  @ObservedObject var viewModel: AlbumViewModel

  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var pins: PinnedStore
  private let playerViewModel = PlayerViewModel.shared

  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  private var columns: [GridItem] {
    if horizontalSizeClass == .regular {
      return Array(repeating: GridItem(.flexible()), count: 4)
    } else {
      return Array(repeating: GridItem(.flexible()), count: 2)
    }
  }

  var filteredAlbums: [Album] {
    let sorted = PinnedStore.sortedAlbumPinsFirst(
      albums: viewModel.downloadedAlbums, order: pins.albumPinOrder)
    if searchAlbum.isEmpty {
      return sorted
    } else {
      return sorted.filter { album in
        album.name.localizedCaseInsensitiveContains(searchAlbum)
          || album.artist.localizedCaseInsensitiveContains(searchAlbum)
          || album.albumArtist.localizedCaseInsensitiveContains(searchAlbum)
      }
    }
  }

  private var pinnedFilteredAlbums: [Album] {
    filteredAlbums.filter { pins.isPinned(album: $0) }
  }

  private var unpinnedFilteredAlbums: [Album] {
    filteredAlbums.filter { !pins.isPinned(album: $0) }
  }

  private var isSearching: Bool {
    !searchAlbum.isEmpty
  }

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    NavigationStack {
      VStack(spacing: 0) {
        #if !targetEnvironment(macCatalyst)
          InlineSearchField(text: $searchAlbum, prompt: "Buscar en descargas")
            .padding(.horizontal)
            .padding(.top, 8)
        #endif
        ScrollView {
          if viewModel.downloadedAlbums.isEmpty && cachedSongs.isEmpty && downloadedSongs.isEmpty
            && downloadViewModel.getRemainingDownloadItems() == 0
          {
            VStack(alignment: .center, spacing: 14) {
              Image(systemName: "arrow.down.circle.dotted")
                .font(.system(size: 56, weight: .light))
                .foregroundColor(accent.opacity(0.8))
                .padding(.top, 36)

              Text("Música sin conexión")
                .customFont(.title2)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)

              Text(
                "Descarga tus álbumes, playlists o canciones para escucharlas al instante sin gastar datos."
              )
              .customFont(.subheadline)
              .foregroundColor(.secondary)
              .multilineTextAlignment(.center)
              .padding(.horizontal, 28)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
          }

          // Active downloads banner
          let remaining = downloadViewModel.getRemainingDownloadItems()
          if remaining > 0 {
            let currentItem = downloadViewModel.downloadItems.first(where: { $0.status == .downloading })
            Button {
              OrfeoHaptics.light()
              showQueueSheet = true
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                  Image(systemName: "icloud.and.arrow.down.fill")
                    .foregroundColor(accent)
                  Text(
                    currentItem.map { "Descargando: \($0.song.title)" }
                      ?? "Cola de descargas activa"
                  )
                  .font(.subheadline.weight(.semibold))
                  .foregroundColor(.primary)
                  .lineLimit(1)
                  Spacer()
                  Text("\(remaining) restante(s)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(accent)
                }
                if let currentItem {
                  ProgressView(value: currentItem.progress, total: 100)
                    .tint(accent)
                }
              }
              .padding(14)
              .background(surface)
              .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                  .stroke(accent.opacity(0.35), lineWidth: 1)
              )
              .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
              .padding(.horizontal, 16)
              .padding(.top, 10)
            }
            .buttonStyle(.plain)
          }

          // Quick offline playback buttons
          if !downloadedSongs.isEmpty {
            HStack(spacing: 10) {
              Button {
                OrfeoHaptics.light()
                let collection = SongCollection(
                  id: "local-all-downloads", name: "Descargas", songs: downloadedSongs)
                playerViewModel.playBySong(idx: 0, item: collection, isFromLocal: true)
              } label: {
                Label("Reproducir offline", systemImage: "play.fill")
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
                let collection = SongCollection(
                  id: "local-all-downloads", name: "Descargas", songs: downloadedSongs)
                playerViewModel.shuffleItem(item: collection, isFromLocal: true)
              } label: {
                Label("Aleatorio", systemImage: "shuffle")
                  .font(.subheadline.weight(.semibold))
                  .frame(maxWidth: .infinity)
                  .padding(.vertical, 9)
                  .background(surface)
                  .foregroundColor(accent)
                  .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                      .stroke(accent.opacity(0.3), lineWidth: 1)
                  )
                  .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
              }
              .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
          }

          // All downloaded songs section
          if !downloadedSongs.isEmpty {
            NavigationLink {
              CachedSongsView(viewModel: viewModel, songs: downloadedSongs, title: "Descargas")
            } label: {
              HStack {
                Image(systemName: "arrow.down.circle.fill")
                  .font(.title3)
                  .foregroundColor(accent)
                  .frame(width: 40)
                VStack(alignment: .leading) {
                  Text("Todas las canciones descargadas")
                    .customFont(.headline)
                  Text("\(downloadedSongs.count) canciones offline")
                    .customFont(.caption1)
                    .foregroundColor(.gray)
                }
                Spacer()
                Image(systemName: "chevron.right")
                  .foregroundColor(.gray)
              }
              .padding(.horizontal)
              .padding(.vertical, 10)
            }
            .buttonStyle(.plain)

            Divider().padding(.horizontal)
          }

          // Cached songs section
          if !cachedSongs.isEmpty {
            NavigationLink {
              CachedSongsView(viewModel: viewModel, songs: cachedSongs, title: "Caché")
            } label: {
              HStack {
                Image(systemName: "music.note.list")
                  .font(.title3)
                  .foregroundColor(accent)
                  .frame(width: 40)
                VStack(alignment: .leading) {
                  Text("En caché reciente")
                    .customFont(.headline)
                  Text("\(cachedSongs.count) canciones")
                    .customFont(.caption1)
                    .foregroundColor(.gray)
                }
                Spacer()
                Image(systemName: "chevron.right")
                  .foregroundColor(.gray)
              }
              .padding(.horizontal)
              .padding(.vertical, 8)
            }
            .buttonStyle(.plain)

            Divider().padding(.horizontal)
          }

          LazyVGrid(columns: columns, spacing: 20) {
            if !isSearching && !pinnedFilteredAlbums.isEmpty {
              Section {
                ForEach(pinnedFilteredAlbums) { album in
                  downloadedAlbumLink(album)
                }
              } header: {
                pinnedSectionHeader
              }
            }

            if !isSearching && !pinnedFilteredAlbums.isEmpty && !unpinnedFilteredAlbums.isEmpty {
              Section {
                ForEach(unpinnedFilteredAlbums) { album in
                  downloadedAlbumLink(album)
                }
              } header: {
                allDownloadsSectionHeader
              }
            } else {
              ForEach(filteredAlbums) { album in
                downloadedAlbumLink(album)
              }
            }
          }
          .padding(.top, 10)
          .playerBottomPadding(active: 100, inactive: 0)
        }
        .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
        .catalystAwareNavigationTitle("Descargas")
        #if targetEnvironment(macCatalyst)
          .catalystAwareSearch(text: $searchAlbum, prompt: "Buscar")
        #endif
        .refreshable {
          viewModel.fetchDownloadedAlbums()
          DispatchQueue.global(qos: .userInitiated).async {
            let c = StreamCacheManager.shared.getCachedSongs()
            let d = AlbumService.shared.getAllDownloadedSongs()
            DispatchQueue.main.async {
              cachedSongs = c
              downloadedSongs = d
            }
          }
        }
        .onAppear {
          DispatchQueue.global(qos: .userInitiated).async {
            let c = StreamCacheManager.shared.getCachedSongs()
            let d = AlbumService.shared.getAllDownloadedSongs()
            DispatchQueue.main.async {
              cachedSongs = c
              downloadedSongs = d
            }
          }
        }
        .onChange(of: downloadViewModel.downloadItems.count) { _ in
          DispatchQueue.global(qos: .userInitiated).async {
            let d = AlbumService.shared.getAllDownloadedSongs()
            DispatchQueue.main.async {
              downloadedSongs = d
            }
          }
        }
        .sheet(isPresented: $showQueueSheet) {
          DownloadQueueView().environmentObject(downloadViewModel)
        }
      }
      .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
    }
  }

  private func downloadedAlbumLink(_ album: Album) -> some View {
    NavigationLink {
      AlbumView(viewModel: viewModel, isDownloadScreen: true)
        .onAppear {
          viewModel.setActiveAlbum(album: album)
        }
    } label: {
      AlbumsView(viewModel: viewModel, album: album, isDownloadScreen: true)
    }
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

  private var pinnedSectionHeader: some View {
    HStack {
      Text("Fijados")
        .customFont(.headline)
      Spacer()
    }
    .padding(.horizontal, 16)
  }

  private var allDownloadsSectionHeader: some View {
    HStack {
      Text("Todas las descargas")
        .customFont(.headline)
      Spacer()
    }
    .padding(.horizontal, 16)
  }
}

struct DownloadsView_Previews: PreviewProvider {
  @StateObject static var viewModel: AlbumViewModel = AlbumViewModel()

  static var previews: some View {
    DownloadsView(viewModel: viewModel)
      .environmentObject(DownloadViewModel())
      .environmentObject(PinnedStore())
  }
}
