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
  @State private var storageDownloadsBytes: Int64 = 0
  @State private var storageCacheBytes: Int64 = 0
  @State private var travelModeEnabled: Bool = UserDefaultsManager.travelModeEnabled
  @State private var travelModeMaxGB: Double = UserDefaultsManager.travelModeMaxGB
  @ObservedObject private var networkMonitor = NetworkMonitor.shared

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
    !searchAlbum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var filteredOfflineSongs: [Song] {
    let q = searchAlbum.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return [] }
    var seen = Set<String>()
    let combined = (downloadedSongs + cachedSongs).filter { seen.insert($0.id).inserted }
    return combined.filter { s in
      s.title.localizedCaseInsensitiveContains(q)
        || s.artist.localizedCaseInsensitiveContains(q)
        || s.albumName.localizedCaseInsensitiveContains(q)
    }
  }

  private func formattedBytes(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.allowedUnits = [.useMB, .useGB]
    f.countStyle = .file
    return f.string(fromByteCount: max(0, bytes))
  }

  private func reloadOfflineData() {
    DispatchQueue.global(qos: .userInitiated).async {
      let c = StreamCacheManager.shared.getCachedSongs()
      let d = AlbumService.shared.getAllDownloadedSongs()
      let sizes = AlbumService.shared.computeLocalStorageBytes()
      DispatchQueue.main.async {
        cachedSongs = c
        downloadedSongs = d
        storageDownloadsBytes = sizes.downloads
        storageCacheBytes = sizes.cache
      }
    }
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

          // Local iPhone storage summary card
          if !isSearching && (storageDownloadsBytes > 0 || storageCacheBytes > 0) {
            HStack(spacing: 12) {
              Image(systemName: "internaldrive.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(accent)
              VStack(alignment: .leading, spacing: 2) {
                Text("Almacenamiento offline")
                  .font(.caption.weight(.bold))
                  .foregroundColor(.primary)
                Text("Descargas: \(formattedBytes(storageDownloadsBytes)) · Caché: \(formattedBytes(storageCacheBytes))")
                  .font(.caption2)
                  .foregroundColor(.secondary)
              }
              Spacer()
              if storageCacheBytes > 0 {
                Button {
                  OrfeoHaptics.medium()
                  StreamCacheManager.shared.clearCache()
                  reloadOfflineData()
                  OrfeoToastCenter.shared.show("Caché vaciada", icon: "sparkles")
                } label: {
                  Text("Limpiar caché")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.black)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(accent))
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(accent.opacity(0.2), lineWidth: 0.8)
            )
            .padding(.horizontal, 16)
            .padding(.top, 10)
          }

          // Travel Mode (Auto-download liked songs on Wi-Fi for San Javier <-> Talca route)
          if !isSearching {
            VStack(alignment: .leading, spacing: 10) {
              HStack(spacing: 10) {
                Image(systemName: "car.fill")
                  .font(.system(size: 16, weight: .semibold))
                  .foregroundColor(accent)
                VStack(alignment: .leading, spacing: 2) {
                  Text("Modo Listo para el viaje")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.primary)
                  Text("Auto-descarga tus Me gusta en Wi-Fi (máx \(Int(travelModeMaxGB)) GB)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                }
                Spacer()
                Toggle("", isOn: $travelModeEnabled)
                  .labelsHidden()
                  .tint(accent)
                  .onChange(of: travelModeEnabled) { newVal in
                    UserDefaultsManager.travelModeEnabled = newVal
                    if newVal {
                      OrfeoToastCenter.shared.show("Modo viaje activado (solo Wi-Fi)", icon: "car.fill")
                    }
                  }
              }

              if travelModeEnabled {
                HStack(spacing: 8) {
                  ForEach([2.0, 4.0, 8.0, 12.0], id: \.self) { gb in
                    let sel = abs(travelModeMaxGB - gb) < 0.1
                    Button {
                      travelModeMaxGB = gb
                      UserDefaultsManager.travelModeMaxGB = gb
                    } label: {
                      Text("\(Int(gb)) GB")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(sel ? .black : .primary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(sel ? accent : Color.white.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                  }
                  Spacer()
                  Button {
                    OrfeoHaptics.medium()
                    let downloadedIds = Set(downloadedSongs.map { $0.mediaFileId.isEmpty ? $0.id : $0.mediaFileId })
                    let missing = viewModel.starredSongs.filter { s in
                      let key = s.mediaFileId.isEmpty ? s.id : s.mediaFileId
                      return !downloadedIds.contains(key)
                    }
                    if missing.isEmpty {
                      OrfeoToastCenter.shared.show("Todos tus Me gusta ya están offline", icon: "checkmark.circle.fill")
                    } else {
                      downloadViewModel.addBatchItems(songs: Array(missing.prefix(30)))
                      OrfeoToastCenter.shared.show("Descargando \(min(30, missing.count)) Me gusta...", icon: "arrow.down.circle.fill")
                    }
                  } label: {
                    Text(networkMonitor.isWiFi ? "Sincronizar Wi-Fi" : "Sincronizar")
                      .font(.caption2.weight(.bold))
                      .foregroundColor(.black)
                      .padding(.horizontal, 10)
                      .padding(.vertical, 5)
                      .background(Capsule().fill(accent))
                  }
                  .buttonStyle(.plain)
                }
              }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
              RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(accent.opacity(0.2), lineWidth: 0.8)
            )
            .padding(.horizontal, 16)
            .padding(.top, 8)
          }

          // Search results for individual offline songs when typing in Downloads search
          if isSearching {
            let matchingSongs = filteredOfflineSongs
            if !matchingSongs.isEmpty {
              VStack(alignment: .leading, spacing: 6) {
                Text("CANCIONES OFFLINE (\(matchingSongs.count))")
                  .font(.system(size: 11, weight: .bold))
                  .tracking(0.8)
                  .foregroundColor(accent)
                  .padding(.horizontal, 16)
                  .padding(.top, 10)

                LazyVStack(spacing: 2) {
                  ForEach(Array(matchingSongs.enumerated()), id: \.element.id) { idx, song in
                    let cover = viewModel.getAlbumCoverArt(
                      id: song.albumId, artistName: song.artist, albumName: song.albumName)
                    HStack(spacing: 10) {
                      OrfeoArtworkView(pathOrUrl: cover, size: 42, cornerRadius: 8)
                      VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                          .customFont(.subheadline)
                          .fontWeight(.semibold)
                          .foregroundColor(.primary)
                          .lineLimit(1)
                        Text("\(song.artist) · \(song.albumName)")
                          .customFont(.caption1)
                          .foregroundColor(.secondary)
                          .lineLimit(1)
                      }
                      Spacer()
                      Text(timeString(for: song.duration))
                        .customFont(.caption2)
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .contentShape(Rectangle())
                    .spotifySwipeActions(
                      onQueue: {
                        playerViewModel.playNext(song: song, contextName: "Descargas", isFromLocal: true)
                        OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
                      }
                    )
                    .onTapGesture {
                      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                      OrfeoHaptics.light()
                      let col = SongCollection(id: "offline-search", name: "Descargas", songs: matchingSongs)
                      playerViewModel.playBySong(idx: idx, item: col, isFromLocal: true)
                    }
                  }
                }
              }
            } else if filteredAlbums.isEmpty {
              OrfeoEmptyStateView(
                icon: "magnifyingglass",
                title: "Sin coincidencias offline",
                subtitle: "No hay canciones ni álbumes descargados para \"\(searchAlbum)\"."
              )
            }
          }

          // Quick offline playback buttons
          if !isSearching && !downloadedSongs.isEmpty {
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
        .background(OrfeoThemeBackgroundView(style: backgroundStyle))
        .catalystAwareNavigationTitle("Descargas")
        #if targetEnvironment(macCatalyst)
          .catalystAwareSearch(text: $searchAlbum, prompt: "Buscar")
        #endif
        .refreshable {
          viewModel.fetchDownloadedAlbums()
          reloadOfflineData()
        }
        .onAppear {
          reloadOfflineData()
        }
        .onChange(of: downloadViewModel.downloadItems.count) { _ in
          reloadOfflineData()
        }
        .sheet(isPresented: $showQueueSheet) {
          DownloadQueueView().environmentObject(downloadViewModel)
        }
      }
      .background(OrfeoThemeBackgroundView(style: backgroundStyle))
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
