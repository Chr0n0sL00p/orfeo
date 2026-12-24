//
//  HomeView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import SwiftUI

struct HomeView: View {
  @ObservedObject var viewModel: AuthViewModel
  @ObservedObject private var networkMonitor = NetworkMonitor.shared
  @State private var showLoginSheet: Bool = false
  @State private var loadingAIMixMood: String? = nil

  @EnvironmentObject var floooViewModel: FloooViewModel
  @EnvironmentObject var albumViewModel: AlbumViewModel
  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var libraryRouter: LibraryRouter
  @EnvironmentObject var pins: PinnedStore
  @ObservedObject private var playHistory = OrfeoPlayHistoryStore.shared
  private let playerViewModel = PlayerViewModel.shared

  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  private enum ConnectionState {
    case online
    case offline
    case expired
    case freshInstall
  }

  private var connectionState: ConnectionState {
    if viewModel.isLoggedIn {
      return networkMonitor.isServerReachable ? .online : .offline
    } else if hasConfiguredServer() {
      return .expired
    } else {
      return .freshInstall
    }
  }

  private var statusColor: Color {
    switch connectionState {
    case .online:
      return Color(red: 0.25, green: 0.82, blue: 0.54)
    case .offline, .expired:
      return .orange
    case .freshInstall:
      return .red
    }
  }

  private var statusLabel: String {
    switch connectionState {
    case .online:
      return "En línea"
    case .offline:
      return "Modo offline"
    case .expired:
      return "Sesión expirada"
    case .freshInstall:
      return "Sin servidor"
    }
  }

  private var greetingText: String {
    let hour = Calendar.current.component(.hour, from: Date())
    switch hour {
    case 5..<12:
      return "Buenos días"
    case 12..<20:
      return "Buenas tardes"
    default:
      return "Buenas noches"
    }
  }

  private func hasConfiguredServer() -> Bool {
    UserDefaults.standard.string(forKey: "serverURL") != nil
  }

  private func shouldShowLoginSheet() -> Binding<Bool> {
    Binding(
      get: {
        showLoginSheet && !viewModel.isLoggedIn
      },
      set: { newValue in
        showLoginSheet = newValue
      }
    )
  }

  private func playShuffleAll() {
    guard !albumViewModel.songs.isEmpty else { return }
    OrfeoHaptics.light()
    var playlist = Playlist(name: "Mix Aleatorio")
    playlist.songs = albumViewModel.songs
    playerViewModel.shuffleItem(item: playlist, isFromLocal: false)
    OrfeoToastCenter.shared.show("Reproduciendo Mix Aleatorio", icon: "shuffle")
  }

  private func playQuickArtistMix(artist: Artist) {
    let artistSongs = albumViewModel.songs.filter {
      $0.artist.caseInsensitiveCompare(artist.name) == .orderedSame
    }
    if let seed = artistSongs.randomElement() ?? artistSongs.first {
      albumViewModel.startMix(from: seed, playerViewModel: playerViewModel)
    } else if !albumViewModel.songs.isEmpty {
      playShuffleAll()
    }
  }

  @ViewBuilder
  private func compactQuickCard(
    title: String,
    artworkPath: String?,
    icon: String,
    accent: Color,
    surface: Color
  ) -> some View {
    HStack(spacing: 10) {
      if let artworkPath, !artworkPath.isEmpty {
        OrfeoArtworkView(pathOrUrl: artworkPath, size: 52, cornerRadius: 0)
      } else {
        ZStack {
          LinearGradient(
            colors: [accent.opacity(0.32), accent.opacity(0.12)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
          )
          Image(systemName: icon)
            .font(.system(size: 18, weight: .bold))
            .foregroundColor(accent)
        }
        .frame(width: 52, height: 52)
      }

      Text(title)
        .font(.system(size: 13, weight: .semibold))
        .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
        .lineLimit(2)
        .multilineTextAlignment(.leading)

      Spacer(minLength: 4)
    }
    .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52, alignment: .leading)
    .background(surface)
    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
    )
  }

  @ViewBuilder
  private func albumCarousel(title: String, albums: [Album], surface: Color) -> some View {
    if !albums.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text(title)
          .customFont(.headline)
          .fontWeight(.bold)
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
          .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 12) {
            ForEach(albums.prefix(12), id: \.id) { album in
              NavigationLink {
                AlbumView(viewModel: albumViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear {
                    albumViewModel.setActiveAlbum(album: album)
                  }
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  OrfeoArtworkView(
                    pathOrUrl: albumViewModel.getAlbumCoverArt(id: album.id, albumCover: album.albumCover),
                    size: 136,
                    cornerRadius: 10
                  )

                  Text(album.name)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                    .lineLimit(1)

                  Text(album.artist)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                }
                .frame(width: 136, alignment: .leading)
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
          .padding(.horizontal, 16)
        }
      }
    }
  }

  @ViewBuilder
  private func playlistCarousel(playlists: [Playlist]) -> some View {
    if !playlists.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Tus Playlists")
          .customFont(.headline)
          .fontWeight(.bold)
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
          .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 12) {
            ForEach(playlists.prefix(12), id: \.id) { playlist in
              NavigationLink {
                PlaylistDetailView()
                  .environmentObject(albumViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear { albumViewModel.setActivePlaylist(playlist: playlist) }
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  OrfeoArtworkView(
                    pathOrUrl: albumViewModel.getPlaylistCoverArt(
                      id: playlist.id, coverArtId: playlist.coverArtId, playlistName: playlist.name
                    ),
                    size: 136,
                    cornerRadius: 10,
                    placeholderIcon: "music.note.list"
                  )

                  Text(playlist.name)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                    .lineLimit(1)

                  Text(playlist.songs.isEmpty ? playlist.ownerName : "\(playlist.songs.count) pistas")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                }
                .frame(width: 136, alignment: .leading)
              }
              .buttonStyle(.plain)
              .contextMenu {
                PlaylistQueueMenu(player: playerViewModel, playlist: playlist)
                Button {
                  pins.toggle(playlist: playlist)
                } label: {
                  Label(
                    PinnedKind.playlist.toggleTitle(pinned: pins.isPinned(playlist: playlist)),
                    systemImage: pins.isPinned(playlist: playlist) ? "pin.slash" : "pin")
                }
              }
            }
          }
          .padding(.horizontal, 16)
        }
      }
    }
  }

  @ViewBuilder
  private func quickMixesCarousel(accent: Color, surface: Color) -> some View {
    let mixArtists = Array(albumViewModel.artists.prefix(8))
    if !mixArtists.isEmpty && !albumViewModel.songs.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Mixes rápidos")
          .customFont(.headline)
          .fontWeight(.bold)
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
          .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 12) {
            ForEach(mixArtists, id: \.id) { artist in
              let artistImg = artist.mediumImageURL ?? artist.smallImageURL ?? artist.largeImageURL ?? ""
              let cover = albumViewModel.getArtistCoverArt(id: artist.id, imageURL: artistImg)
              Button {
                playQuickArtistMix(artist: artist)
              } label: {
                ZStack(alignment: .bottomLeading) {
                  OrfeoArtworkView(
                    pathOrUrl: cover,
                    size: 136,
                    cornerRadius: 12,
                    placeholderIcon: "sparkles"
                  )

                  LinearGradient(
                    colors: [.clear, .black.opacity(0.84)],
                    startPoint: .center,
                    endPoint: .bottom
                  )
                  .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                  VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                      Image(systemName: "sparkles")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(accent)
                      Text("MIX")
                        .font(.system(size: 9.5, weight: .bold))
                        .tracking(0.8)
                        .foregroundColor(accent)
                    }
                    Text(artist.name)
                      .font(.system(size: 13, weight: .bold))
                      .foregroundColor(.white)
                      .lineLimit(1)
                  }
                  .padding(10)
                }
                .frame(width: 136, height: 136)
                .overlay(
                  RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(accent.opacity(0.22), lineWidth: 0.8)
                )
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, 16)
        }
      }
    }
  }

  @ViewBuilder
  private func artistsCarousel(artists: [Artist]) -> some View {
    if !artists.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text("Tus Artistas")
          .customFont(.headline)
          .fontWeight(.bold)
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
          .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 14) {
            ForEach(artists.prefix(12), id: \.id) { artist in
              let artistImg = artist.mediumImageURL ?? artist.smallImageURL ?? artist.largeImageURL ?? ""
              let cover = albumViewModel.getArtistCoverArt(id: artist.id, imageURL: artistImg)
              NavigationLink {
                ArtistDetailView(artist: artist)
                  .environmentObject(albumViewModel)
                  .environmentObject(downloadViewModel)
              } label: {
                VStack(spacing: 7) {
                  OrfeoArtworkView(
                    pathOrUrl: cover,
                    size: 92,
                    cornerRadius: 46,
                    placeholderIcon: "music.mic"
                  )

                  Text(artist.name)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                    .lineLimit(1)
                    .frame(width: 92)
                }
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, 16)
        }
      }
    }
  }

  private var mainContent: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    return ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        // Header: Greeting + Connection pill + Search & Account buttons
        HStack(alignment: .center, spacing: 12) {
          VStack(alignment: .leading, spacing: 4) {
            Text(greetingText)
              .font(.system(size: 27, weight: .bold))
              .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))

            HStack(spacing: 6) {
              Circle()
                .fill(statusColor)
                .frame(width: 7, height: 7)
              Text("Orfeo · \(statusLabel)")
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            }
            .contentShape(Rectangle())
            .onTapGesture {
              OrfeoHaptics.light()
              NetworkMonitor.shared.probeServerReachability { reachable in
                if reachable {
                  OrfeoToastCenter.shared.show("Conectado a Odiseo", icon: "checkmark.circle.fill")
                } else {
                  OrfeoToastCenter.shared.show("Odiseo sin respuesta (verifica Tailscale)", icon: "wifi.slash")
                }
              }
            }
          }

          Spacer()

          NavigationLink {
            LibrarySearchTabView(wrapInNavigationStack: false)
              .environmentObject(albumViewModel)
              .environmentObject(downloadViewModel)
              .environmentObject(viewModel)
          } label: {
            Image(systemName: "magnifyingglass")
              .font(.system(size: 17, weight: .semibold))
              .foregroundColor(accent)
              .frame(width: 36, height: 36)
              .background(surface)
              .clipShape(Circle())
              .overlay(Circle().stroke(accent.opacity(0.22), lineWidth: 0.8))
          }
          .buttonStyle(.plain)
          .accessibilityLabel("Buscar en tu biblioteca")

          Menu {
            Button(action: {
              showLoginSheet = true
            }) {
              if !viewModel.isLoggedIn {
                Text("Iniciar sesión")
              } else {
                Text("Conectado como \(viewModel.user?.name ?? "")")
              }
            }
            .disabled(viewModel.isLoggedIn)

            if viewModel.isLoggedIn {
              Button(role: .destructive, action: {
                viewModel.logout()
              }) {
                Text("Cerrar sesión")
              }
            }
          } label: {
            ZStack {
              Image(systemName: "person.crop.circle.fill")
                .font(.system(size: 32))
                .foregroundColor(accent)

              Circle()
                .fill(statusColor)
                .frame(width: 10, height: 10)
                .offset(x: 11, y: -11)
            }
          }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)

        // Spotify Compact 2-Column Quick Access Grid (non-lazy HStack rows prevent iOS ScrollView+.refreshable LazyVGrid hit-test shift)
        VStack(spacing: 8) {
          HStack(spacing: 8) {
            NavigationLink {
              LikedSongsView()
                .environmentObject(albumViewModel)
                .environmentObject(downloadViewModel)
            } label: {
              compactQuickCard(
                title: "Tus Me Gusta",
                artworkPath: nil,
                icon: "heart.fill",
                accent: accent,
                surface: surface
              )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            Button {
              playShuffleAll()
            } label: {
              compactQuickCard(
                title: "Mix Aleatorio",
                artworkPath: nil,
                icon: "shuffle",
                accent: accent,
                surface: surface
              )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
            .disabled(albumViewModel.songs.isEmpty)
          }

          HStack(spacing: 8) {
            NavigationLink {
              SongsView()
                .environmentObject(albumViewModel)
                .environmentObject(downloadViewModel)
            } label: {
              compactQuickCard(
                title: albumViewModel.songs.isEmpty ? "Canciones" : "Canciones (\(albumViewModel.songs.count))",
                artworkPath: nil,
                icon: "music.note",
                accent: accent,
                surface: surface
              )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)

            NavigationLink {
              PlaylistView()
                .environmentObject(albumViewModel)
                .environmentObject(downloadViewModel)
            } label: {
              compactQuickCard(
                title: "Playlists",
                artworkPath: nil,
                icon: "music.note.list",
                accent: accent,
                surface: surface
              )
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity)
          }

          let recentQuick = Array(albumViewModel.recentlyPlayedAlbums.prefix(4))
          ForEach(Array(stride(from: 0, to: recentQuick.count, by: 2)), id: \.self) { rowStart in
            HStack(spacing: 8) {
              let leftAlbum = recentQuick[rowStart]
              NavigationLink {
                AlbumView(viewModel: albumViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear { albumViewModel.setActiveAlbum(album: leftAlbum) }
              } label: {
                compactQuickCard(
                  title: leftAlbum.name,
                  artworkPath: albumViewModel.getAlbumCoverArt(id: leftAlbum.id, albumCover: leftAlbum.albumCover),
                  icon: "square.stack",
                  accent: accent,
                  surface: surface
                )
              }
              .buttonStyle(.plain)
              .frame(maxWidth: .infinity)

              if rowStart + 1 < recentQuick.count {
                let rightAlbum = recentQuick[rowStart + 1]
                NavigationLink {
                  AlbumView(viewModel: albumViewModel)
                    .environmentObject(downloadViewModel)
                    .onAppear { albumViewModel.setActiveAlbum(album: rightAlbum) }
                } label: {
                  compactQuickCard(
                    title: rightAlbum.name,
                    artworkPath: albumViewModel.getAlbumCoverArt(id: rightAlbum.id, albumCover: rightAlbum.albumCover),
                    icon: "square.stack",
                    accent: accent,
                    surface: surface
                  )
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
              } else {
                Color.clear
                  .frame(maxWidth: .infinity, minHeight: 52, maxHeight: 52)
              }
            }
          }
        }
        .padding(.horizontal, 16)

        if !viewModel.isLoggedIn {
          Button {
            showLoginSheet = true
          } label: {
            HStack {
              Image(systemName: "server.rack")
                .foregroundColor(accent)
              Text("Conectar servidor Navidrome")
                .font(.subheadline.weight(.semibold))
              Spacer()
              Image(systemName: "chevron.right")
                .font(.caption)
                .foregroundColor(.secondary)
            }
            .padding(14)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          }
          .buttonStyle(.plain)
          .padding(.horizontal, 16)
        }

        if connectionState == .online {
          aiMixCarouselSection
        }

        if !playHistory.entries.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("Últimas canciones reproducidas")
              .customFont(.headline)
              .fontWeight(.bold)
              .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
              .padding(.horizontal, 16)

            ScrollView(.horizontal, showsIndicators: false) {
              LazyHStack(spacing: 12) {
                let historySongs = playHistory.asSongs()
                ForEach(Array(playHistory.entries.prefix(15).enumerated()), id: \.element.id) { idx, entry in
                  let cover = albumViewModel.getAlbumCoverArt(
                    id: entry.albumId, artistName: entry.artist, albumName: entry.albumName)
                  Button {
                    OrfeoHaptics.light()
                    let col = SongCollection(id: "play-history", name: "Historial", songs: historySongs)
                    playerViewModel.playBySong(idx: idx, item: col, isFromLocal: !viewModel.isLoggedIn)
                  } label: {
                    VStack(alignment: .leading, spacing: 6) {
                      OrfeoArtworkView(pathOrUrl: cover, size: 118, cornerRadius: 10)
                      Text(entry.title)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                        .lineLimit(1)
                      Text(entry.artist)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    }
                    .frame(width: 118, alignment: .leading)
                  }
                  .buttonStyle(.plain)
                }
              }
              .padding(.horizontal, 16)
            }
          }
        }

        albumCarousel(
          title: "Escuchado recientemente",
          albums: albumViewModel.recentlyPlayedAlbums,
          surface: surface
        )

        quickMixesCarousel(accent: accent, surface: surface)

        albumCarousel(
          title: "Agregado recientemente",
          albums: albumViewModel.recentlyAddedAlbums,
          surface: surface
        )

        playlistCarousel(playlists: albumViewModel.playlists)

        artistsCarousel(artists: albumViewModel.artists)
      }
      .playerBottomPadding(active: 120, inactive: 24)
    }
    .background(OrfeoThemeBackgroundView(style: backgroundStyle))
    .onAppear {
      if viewModel.isLoggedIn {
        albumViewModel.fetchRecentlyPlayedAlbums()
        albumViewModel.fetchRecentlyAddedAlbums()
        if albumViewModel.playlists.isEmpty {
          albumViewModel.getPlaylists()
        }
        if albumViewModel.artists.isEmpty {
          albumViewModel.getArtists()
        }
        if albumViewModel.songs.isEmpty {
          albumViewModel.fetchAllSongs()
        }
      }
    }
    .refreshable {
      if viewModel.isLoggedIn {
        albumViewModel.fetchRecentlyPlayedAlbums()
        albumViewModel.fetchRecentlyAddedAlbums()
        albumViewModel.getPlaylists()
        albumViewModel.getArtists()
        await albumViewModel.refreshAllSongs()
      }
    }
  }

  private var loginContent: some View {
    Login(viewModel: viewModel, showLoginSheet: $showLoginSheet)
      .onDisappear {
        if viewModel.isLoggedIn {
          self.floooViewModel.checkScanStatus()
        }
      }
  }

  private struct AIMixPreset: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let colors: [Color]
  }

  private var aiMixPresets: [AIMixPreset] {
    [
      AIMixPreset(id: "viaje", title: "Ruta San Javier", subtitle: "Para manejar", icon: "car.fill", colors: [Color(red: 0.85, green: 0.45, blue: 0.12), Color(red: 0.45, green: 0.18, blue: 0.08)]),
      AIMixPreset(id: "chill", title: "Chill Noche", subtitle: "Desconectar", icon: "moon.stars.fill", colors: [Color(red: 0.28, green: 0.24, blue: 0.68), Color(red: 0.12, green: 0.10, blue: 0.32)]),
      AIMixPreset(id: "energia", title: "Energía Full", subtitle: "Alto BPM", icon: "bolt.fill", colors: [Color(red: 0.82, green: 0.18, blue: 0.24), Color(red: 0.42, green: 0.08, blue: 0.14)]),
      AIMixPreset(id: "carrete", title: "Carrete", subtitle: "Cumbia y hits", icon: "sparkles", colors: [Color(red: 0.78, green: 0.18, blue: 0.56), Color(red: 0.36, green: 0.09, blue: 0.32)]),
      AIMixPreset(id: "descubrir", title: "Joyas Ocultas", subtitle: "Poco escuchado", icon: "wand.and.stars", colors: [Color(red: 0.10, green: 0.58, blue: 0.56), Color(red: 0.06, green: 0.26, blue: 0.32)]),
    ]
  }

  private var aiMixCarouselSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 6) {
        Image(systemName: "sparkles")
          .font(.subheadline.weight(.bold))
          .foregroundColor(OrfeoTheme.accentColor(for: accentPreset))
        Text("Mix IA · Groq")
          .customFont(.headline)
          .fontWeight(.bold)
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
      }
      .padding(.horizontal, 16)

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
          ForEach(aiMixPresets) { preset in
            let isLoading = loadingAIMixMood == preset.id
            Button {
              guard loadingAIMixMood == nil else { return }
              OrfeoHaptics.medium()
              loadingAIMixMood = preset.id
              AlbumService.shared.fetchAIMix(mood: preset.id) { result in
                DispatchQueue.main.async {
                  loadingAIMixMood = nil
                  switch result {
                  case .success(let mix):
                    guard !mix.songs.isEmpty else {
                      OrfeoToastCenter.shared.show("Sin canciones para este mix", icon: "exclamationmark.triangle")
                      return
                    }
                    let col = SongCollection(id: "ai-mix-\(preset.id)", name: mix.title, songs: mix.songs)
                    playerViewModel.playBySong(idx: 0, item: col, isFromLocal: false)
                    OrfeoToastCenter.shared.show("\(mix.title) (\(mix.songs.count) temas)", icon: "sparkles")
                  case .failure:
                    OrfeoToastCenter.shared.show("No se pudo generar el Mix IA", icon: "exclamationmark.triangle")
                  }
                }
              }
            } label: {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                  Image(systemName: preset.icon)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundColor(.white)
                  Spacer()
                  if isLoading {
                    ProgressView()
                      .tint(.white)
                      .scaleEffect(0.8)
                  } else {
                    Image(systemName: "play.circle.fill")
                      .font(.system(size: 20))
                      .foregroundColor(.white.opacity(0.88))
                  }
                }
                Spacer(minLength: 4)
                Text(preset.title)
                  .font(.subheadline.weight(.bold))
                  .foregroundColor(.white)
                  .lineLimit(1)
                Text(preset.subtitle)
                  .font(.caption2)
                  .foregroundColor(.white.opacity(0.78))
                  .lineLimit(1)
              }
              .padding(12)
              .frame(width: 146, height: 102, alignment: .leading)
              .background(
                LinearGradient(colors: preset.colors, startPoint: .topLeading, endPoint: .bottomTrailing)
              )
              .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
              .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                  .stroke(Color.white.opacity(0.14), lineWidth: 0.8)
              )
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, 16)
      }
    }
  }

  private func runTravelModeAutoSyncIfNeeded() {
    guard UserDefaultsManager.travelModeEnabled,
      networkMonitor.isWiFi,
      connectionState == .online
    else { return }
    let maxBytes = Int64(UserDefaultsManager.travelModeMaxGB * 1_073_741_824.0)
    let currentBytes = AlbumService.shared.calculateOfflineStorageBytes().downloads
    guard currentBytes < maxBytes else { return }
    let downloadedIds = Set(AlbumService.shared.getAllDownloadedSongs().map { $0.mediaFileId.isEmpty ? $0.id : $0.mediaFileId })
    let missing = albumViewModel.starredSongs.filter { s in
      let key = s.mediaFileId.isEmpty ? s.id : s.mediaFileId
      return !downloadedIds.contains(key)
    }
    if !missing.isEmpty {
      downloadViewModel.addBatchItems(songs: Array(missing.prefix(25)))
    }
  }

  var body: some View {
    NavigationStack(path: $libraryRouter.homePath) {
      Group {
        if UIDevice.current.userInterfaceIdiom == .pad {
          mainContent.fullScreenCover(isPresented: shouldShowLoginSheet()) {
            loginContent
          }
        } else {
          mainContent.sheet(isPresented: shouldShowLoginSheet()) {
            loginContent
          }
        }
      }
      .navigationDestination(for: LibraryDestination.self) { destination in
        LibraryDestinationView(
          destination: destination,
          albumViewModel: albumViewModel,
          playerViewModel: playerViewModel,
          downloadViewModel: downloadViewModel
        )
      }
      .navigationDestination(for: Genre.self) { genre in
        GenreAlbumsView(genre: genre)
          .environmentObject(albumViewModel)
          .environmentObject(downloadViewModel)
      }
      #if targetEnvironment(macCatalyst)
        .catalystAwareNavigationTitle("Home")
      #else
        .toolbar(.hidden, for: .navigationBar)
      #endif
    }
    .onAppear {
      runTravelModeAutoSyncIfNeeded()
    }
  }
}

struct HomeViewPreviews_Previews: PreviewProvider {
  @StateObject static var viewModel: AuthViewModel = AuthViewModel()
  @StateObject static var floooViewModel: FloooViewModel = FloooViewModel()
  @StateObject static var albumViewModel: AlbumViewModel = AlbumViewModel()
  @StateObject static var downloadViewModel: DownloadViewModel = DownloadViewModel()

  static var previews: some View {
    HomeView(viewModel: viewModel)
      .environmentObject(floooViewModel)
      .environmentObject(albumViewModel)
      .environmentObject(downloadViewModel)
      .environmentObject(LibraryRouter())
      .environmentObject(PinnedStore())
  }
}
