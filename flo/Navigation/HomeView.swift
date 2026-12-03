//
//  HomeView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import NukeUI
import SwiftUI

struct HomeView: View {
  @ObservedObject var viewModel: AuthViewModel
  @ObservedObject private var networkMonitor = NetworkMonitor.shared
  @State private var showLoginSheet: Bool = false

  @EnvironmentObject var floooViewModel: FloooViewModel
  @EnvironmentObject var albumViewModel: AlbumViewModel
  @EnvironmentObject var playerViewModel: PlayerViewModel
  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var libraryRouter: LibraryRouter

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
      return .green
    case .offline, .expired:
      return .orange
    case .freshInstall:
      return .red
    }
  }

  private var statusLabel: String {
    switch connectionState {
    case .online:
      return "Conectado"
    case .offline:
      return "Sin conexión"
    case .expired:
      return "Sesión expirada"
    case .freshInstall:
      return "Sin servidor"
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
    var playlist = Playlist(name: "Mix Aleatorio")
    playlist.songs = albumViewModel.songs
    playerViewModel.shuffleItem(item: playlist, isFromLocal: false)
  }

  @ViewBuilder
  private func quickTile(
    title: String,
    subtitle: String,
    icon: String,
    accent: Color,
    surface: Color
  ) -> some View {
    HStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 18, weight: .semibold))
        .foregroundColor(accent)
        .frame(width: 36, height: 36)
        .background(accent.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text(title)
          .font(.subheadline.weight(.semibold))
          .foregroundColor(.primary)
          .lineLimit(1)
        Text(subtitle)
          .font(.caption)
          .foregroundColor(.secondary)
          .lineLimit(1)
      }

      Spacer(minLength: 0)
    }
    .padding(12)
    .background(surface)
    .overlay(
      RoundedRectangle(cornerRadius: 14, style: .continuous)
        .stroke(accent.opacity(0.18), lineWidth: 0.8)
    )
    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
  }

  @ViewBuilder
  private func albumCarousel(title: String, albums: [Album], surface: Color) -> some View {
    if !albums.isEmpty {
      VStack(alignment: .leading, spacing: 10) {
        Text(title)
          .customFont(.headline)
          .fontWeight(.bold)
          .padding(.horizontal, 16)

        ScrollView(.horizontal, showsIndicators: false) {
          LazyHStack(spacing: 12) {
            ForEach(albums.prefix(12), id: \.id) { album in
              NavigationLink {
                AlbumView(viewModel: albumViewModel)
                  .environmentObject(playerViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear {
                    albumViewModel.setActiveAlbum(album: album)
                  }
              } label: {
                VStack(alignment: .leading, spacing: 6) {
                  LazyImage(url: URL(string: albumViewModel.getAlbumCoverArt(id: album.id))) { state in
                    if let image = state.image {
                      image
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                    } else {
                      Rectangle()
                        .fill(surface)
                        .overlay(
                          Image(systemName: "music.note")
                            .foregroundColor(.secondary)
                        )
                    }
                  }
                  .frame(width: 132, height: 132)
                  .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

                  Text(album.name)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)

                  Text(album.artist)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                }
                .frame(width: 132, alignment: .leading)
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
      VStack(alignment: .leading, spacing: 20) {
        // Header
        HStack(alignment: .center) {
          VStack(alignment: .leading, spacing: 4) {
            Text("Orfeo")
              .font(.system(size: 30, weight: .bold))
              .foregroundColor(.primary)

            HStack(spacing: 6) {
              Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
              Text(statusLabel)
                .font(.caption.weight(.medium))
                .foregroundColor(.secondary)
            }
          }

          Spacer()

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

        // Quick Actions 2x2
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
          spacing: 10
        ) {
          NavigationLink {
            SongsView()
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
          } label: {
            quickTile(
              title: "Canciones",
              subtitle: albumViewModel.songs.isEmpty ? "Biblioteca" : "\(albumViewModel.songs.count) pistas",
              icon: "music.note",
              accent: accent,
              surface: surface
            )
          }
          .buttonStyle(.plain)

          NavigationLink {
            LikedSongsView()
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
          } label: {
            quickTile(
              title: "Me gusta",
              subtitle: "Favoritas",
              icon: "heart.fill",
              accent: accent,
              surface: surface
            )
          }
          .buttonStyle(.plain)

          Button {
            playShuffleAll()
          } label: {
            quickTile(
              title: "Aleatorio",
              subtitle: "Reproducir mix",
              icon: "shuffle",
              accent: accent,
              surface: surface
            )
          }
          .buttonStyle(.plain)
          .disabled(albumViewModel.songs.isEmpty)

          NavigationLink {
            PlaylistView()
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
          } label: {
            quickTile(
              title: "Playlists",
              subtitle: albumViewModel.playlists.isEmpty ? "Listas" : "\(albumViewModel.playlists.count) listas",
              icon: "music.note.list",
              accent: accent,
              surface: surface
            )
          }
          .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)

        if !viewModel.isLoggedIn {
          Button {
            showLoginSheet = true
          } label: {
            HStack {
              Image(systemName: "server.rack")
                .foregroundColor(accent)
              Text("Conectar servidor de música")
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

        albumCarousel(
          title: "Escuchado recientemente",
          albums: albumViewModel.recentlyPlayedAlbums,
          surface: surface
        )

        albumCarousel(
          title: "Agregado recientemente",
          albums: albumViewModel.recentlyAddedAlbums,
          surface: surface
        )

        if !albumViewModel.playlists.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("Tus Playlists")
              .customFont(.headline)
              .fontWeight(.bold)
              .padding(.horizontal, 16)

            LazyVStack(spacing: 8) {
              ForEach(albumViewModel.playlists.prefix(6), id: \.id) { playlist in
                NavigationLink {
                  PlaylistDetailView()
                    .environmentObject(albumViewModel)
                    .environmentObject(playerViewModel)
                    .environmentObject(downloadViewModel)
                    .onAppear { albumViewModel.setActivePlaylist(playlist: playlist) }
                } label: {
                  HStack(spacing: 12) {
                    Image(systemName: "music.note.list")
                      .font(.system(size: 16, weight: .semibold))
                      .foregroundColor(accent)
                      .frame(width: 40, height: 40)
                      .background(accent.opacity(0.14))
                      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                      Text(playlist.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                      Text(playlist.songs.isEmpty ? "Abrir lista" : "\(playlist.songs.count) canciones")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                      .font(.caption)
                      .foregroundColor(.secondary)
                  }
                  .padding(.horizontal, 12)
                  .padding(.vertical, 8)
                  .background(surface)
                  .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.horizontal, 16)
          }
        }
      }
      .padding(.bottom, playerContentBottomPadding(viewModel: playerViewModel, iPhoneActive: 120, iPhoneInactive: 24))
    }
    .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
    .onAppear {
      if viewModel.isLoggedIn {
        albumViewModel.fetchRecentlyPlayedAlbums()
        albumViewModel.fetchRecentlyAddedAlbums()
        if albumViewModel.playlists.isEmpty {
          albumViewModel.getPlaylists()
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

  var body: some View {
    NavigationStack(path: $libraryRouter.homePath) {
      Group {
        if UIDevice.current.userInterfaceIdiom == .pad {
          AnyView(
            mainContent.fullScreenCover(isPresented: shouldShowLoginSheet()) {
              loginContent
            })
        } else {
          AnyView(
            mainContent.sheet(isPresented: shouldShowLoginSheet()) {
              loginContent
            })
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
          .environmentObject(playerViewModel)
          .environmentObject(downloadViewModel)
      }
      #if targetEnvironment(macCatalyst)
        .catalystAwareNavigationTitle("Home")
      #endif
    }
  }
}

struct HomeViewPreviews_Previews: PreviewProvider {
  @StateObject static var viewModel: AuthViewModel = AuthViewModel()
  @StateObject static var floooViewModel: FloooViewModel = FloooViewModel()
  @StateObject static var albumViewModel: AlbumViewModel = AlbumViewModel()
  @StateObject static var playerViewModel: PlayerViewModel = PlayerViewModel()
  @StateObject static var downloadViewModel: DownloadViewModel = DownloadViewModel()

  static var previews: some View {
    HomeView(viewModel: viewModel)
      .environmentObject(floooViewModel)
      .environmentObject(albumViewModel)
      .environmentObject(playerViewModel)
      .environmentObject(downloadViewModel)
      .environmentObject(LibraryRouter())
  }
}
