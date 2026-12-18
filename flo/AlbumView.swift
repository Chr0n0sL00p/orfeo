//
//  AlbumView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import NukeUI
import SwiftUI

struct AlbumView: View {
  @Environment(\.dismiss) private var dismiss
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var pins: PinnedStore
  private let playerViewModel = PlayerViewModel.shared

  @ObservedObject var viewModel: AlbumViewModel

  @State private var showAlbumInfo: Bool = false

  @State private var shareDescription: String = ""
  @State private var generatedShareURL: String = ""
  @State private var showShareAlert: Bool = false
  @State private var showShareURLAlert: Bool = false

  @State private var showDownloadSheet: Bool = false
  @State private var showDeleteAlbumAlert: Bool = false
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"

  var isDownloadScreen: Bool = false

  @ViewBuilder
  private var albumArtistLabel: some View {
    let artistName = viewModel.album.albumArtist

    if let artist = viewModel.artistForNavigation(
      id: viewModel.album.resolvedArtistId, name: artistName)
    {
      NavigationLink {
        ArtistDetailView(artist: artist)
          .environmentObject(viewModel)
          .environmentObject(playerViewModel)
          .environmentObject(downloadViewModel)
      } label: {
        Text(artistName)
          .customFont(.title3)
          .multilineTextAlignment(.center)
          .foregroundColor(.accentColor)
      }
      .buttonStyle(.plain)
    } else {
      Text(artistName)
        .customFont(.title3)
        .multilineTextAlignment(.center)
    }
  }

  var body: some View {
    ScrollView {
      VStack {
        if !viewModel.isDownloaded {
          OrfeoArtworkView(
            pathOrUrl: viewModel.album.albumCover,
            size: 280,
            cornerRadius: 12,
            contentMode: .fit,
            highPriority: true
          )
          .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 5)
          .padding(.top, 10)
          .padding(.bottom, 10)
        } else {
          OrfeoArtworkView(
            pathOrUrl: viewModel.getAlbumCoverArt(
              id: viewModel.album.id, artistName: viewModel.album.artist,
              albumName: viewModel.album.name),
            size: 280,
            cornerRadius: 12,
            contentMode: .fit,
            highPriority: true
          )
          .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 5)
          .padding(.top, 10)
        }

        VStack {
          HStack(alignment: .center, spacing: 8) {
            Text(viewModel.album.name)
              .customFont(.title)
              .fontWeight(.bold)
              .multilineTextAlignment(.center)

            if viewModel.album.isExplicit {
              ExplicitBadge()
            }
          }
          .padding(.bottom, 5)

          albumArtistLabel
            .padding(.bottom, 10)

          HStack {
            Text(viewModel.album.genre)
              .customFont(.subheadline)
              .fontWeight(.medium)

            if !viewModel.album.genre.isEmpty && viewModel.album.minYear != 0 {
              Text("•")
                .customFont(.subheadline)
                .fontWeight(.medium)
            }

            Text(viewModel.album.minYear == 0 ? "" : viewModel.album.minYear.description)
              .customFont(.subheadline)
              .fontWeight(.medium)
          }

          let accent = OrfeoTheme.accentColor(for: accentPreset)
          let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

          HStack(spacing: 12) {
            Button(action: {
              OrfeoHaptics.light()
              playerViewModel.playItem(
                item: viewModel.album,
                isFromLocal: viewModel.isDownloaded)
            }) {
              HStack(spacing: 6) {
                Image(systemName: "play.fill")
                  .font(.system(size: 13, weight: .semibold))
                Text("Reproducir")
                  .font(.system(size: 14, weight: .semibold))
              }
              .frame(maxWidth: .infinity)
              .padding(.vertical, 10)
              .background(accent)
              .foregroundColor(Color(red: 0.06, green: 0.05, blue: 0.04))
              .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.album.songs.isEmpty)

            Button(action: {
              OrfeoHaptics.light()
              playerViewModel.shuffleItem(
                item: viewModel.album,
                isFromLocal: viewModel.isDownloaded)
            }) {
              HStack(spacing: 6) {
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
                Capsule().stroke(accent.opacity(0.32), lineWidth: 1)
              )
              .clipShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(viewModel.album.songs.isEmpty)
          }
          .padding(.horizontal, 14)
          .padding(.vertical, 10)
        }.padding(10)

        if viewModel.isLoading && viewModel.album.songs.isEmpty {
          VStack(spacing: 4) {
            ForEach(0..<6, id: \.self) { _ in
              OrfeoSkeletonRow()
            }
          }
          .padding(.horizontal, 16)
        }

        SongView(
          viewModel: viewModel, playerViewModel: playerViewModel, isDownloadScreen: isDownloadScreen
        )
        .environmentObject(downloadViewModel)

      }.playerBottomPadding(active: 100, inactive: 10)
    }
    .background(OrfeoThemeBackgroundView(style: backgroundStyle))
    .refreshable {
      viewModel.setActiveAlbum(album: viewModel.album)
    }
    .toolbar {
      if !isDownloadScreen {
        DownloadButton(
          isDownloading: downloadViewModel.isDownloading(viewModel.album.name),
          isDownloaded: downloadViewModel.isDownloading(viewModel.album.name)
            ? downloadViewModel.isDownloaded(viewModel.album.name) : viewModel.isDownloaded,
          progress: downloadViewModel.getDownloadedTrackProgress(albumName: viewModel.album.name)
            / 100
        ) {
          if viewModel.isDownloaded {
            showDeleteAlbumAlert.toggle()
          } else {
            if downloadViewModel.isDownloading(viewModel.album.name) {
              downloadViewModel.cancelCurrentAlbumDownload(albumName: viewModel.album.name)
            } else {
              viewModel.downloadAlbum(viewModel.album)
              downloadViewModel.addItem(viewModel.album)
            }
          }
        }

        Menu {
          Button(
            PinnedKind.album.toggleTitle(pinned: pins.isPinned(album: viewModel.album)),
            action: {
              pins.toggle(album: viewModel.album)
            })
          Button(
            "Información del álbum",
            action: {
              self.showAlbumInfo.toggle()
              viewModel.getAlbumInfo()
            })
          Button(
            "Compartir",
            action: {
              self.showShareAlert = true
            })
        } label: {
          Label("Opciones del álbum", systemImage: "ellipsis.circle")
            .labelStyle(.iconOnly)
            .fixedSize()
        }
        .catalystNativeMenuStyle()
      } else {
        Button(action: {
          pins.toggle(album: viewModel.album)
        }) {
          Label(
            pins.isPinned(album: viewModel.album) ? "Desfijar álbum" : "Fijar álbum",
            systemImage: pins.isPinned(album: viewModel.album)
              ? "pin.fill" : "pin"
          )
        }
        Button(action: {
          showDeleteAlbumAlert.toggle()
        }) {
          Label("", systemImage: "checkmark.circle.fill")
        }
      }

      if downloadViewModel.hasDownloadQueue() {
        Button(action: {
          showDownloadSheet.toggle()
        }) {
          Label("", systemImage: "icloud.and.arrow.down")
        }
      }
    }
    .alert("'\(viewModel.album.name)' has been downloaded", isPresented: $showDeleteAlbumAlert) {
      Button("Cancel", role: .cancel) {
        showDeleteAlbumAlert.toggle()
      }
      if !isDownloadScreen {
        Button("Redownload Album") {
          downloadViewModel.addItem(viewModel.album)
        }
        Button("Redownload Album (force)", role: .destructive) {
          downloadViewModel.addItem(viewModel.album, forceAll: true)
        }
      }
      Button("Remove Download", role: .destructive) {
        viewModel.removeDownloadedAlbum(album: viewModel.album)
        if isDownloadScreen {
          dismiss()
          viewModel.fetchDownloadedAlbums()
        } else {
          downloadViewModel.clearCurrentAlbumDownload(albumName: viewModel.album.name)
        }
      }
    }
    .onAppear {
      viewModel.getArtists()
    }
    .onReceive(downloadViewModel.$downloadWatcher) { newValue in
      if newValue {
        viewModel.setActiveAlbum(album: viewModel.album)
        downloadViewModel.downloadWatcher = false  // uh anti pattern
      }
    }
    .alert(
      "Share album '\(viewModel.album.name)'",
      isPresented: $showShareAlert
    ) {
      Button("Cancel", role: .cancel) {
        self.shareDescription = ""
      }
      Button("Share") {
        self.viewModel.shareAlbum(description: self.shareDescription) { result in
          UIPasteboard.general.string = result

          self.generatedShareURL = result
          self.showShareAlert = false
          self.showShareURLAlert = true
        }
      }
      TextField("Description (i.e: for my wife)", text: $shareDescription)
    } message: {
      Text(
        "Share features with Download option is disabled, please update directly in Navidrome UI if needed"
      )
    }.alert(
      "Link copied to clipboard! (\(self.generatedShareURL))",
      isPresented: $showShareURLAlert
    ) {
      Button("OK", role: .cancel) {
        self.shareDescription = ""
        self.generatedShareURL = ""

        self.showShareURLAlert = false
      }
    }
    .sheet(isPresented: $showAlbumInfo) {
      AlbumInfo(album: viewModel.album)
    }
    .sheet(isPresented: $showDownloadSheet) {
      DownloadQueueView().environmentObject(downloadViewModel)
        .onDisappear {
          viewModel.setActiveAlbum(album: viewModel.album)
        }
    }
  }
}

struct AlbumViewPreview_Previews: PreviewProvider {
  static var songs: [Song] = [
    Song(
      id: "0", title: "Song 1", albumId: "", albumName: "Album name", artist: "",
      trackNumber: 1, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "0"),
    Song(
      id: "1", title: "Song 2", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 2, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "1"),
    Song(
      id: "2", title: "Song 3", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 3, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "2"),
    Song(
      id: "3", title: "Song 4", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 4, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "3"),
    Song(
      id: "4", title: "Song 6", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 5, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "4"),
    Song(
      id: "5", title: "Song 6", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 6, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "5"),
    Song(
      id: "6", title: "Song 7", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 7, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "6"),
    Song(
      id: "7", title: "Song 8", albumId: "", albumName: "Album name", artist: "Artist Name",
      trackNumber: 8, discNumber: 0, bitRate: 0,
      sampleRate: 44100,
      suffix: "mp4a", duration: 200, mediaFileId: "7"),
  ]

  static var album: Album = Album(
    name: "Album name", artist: "Artist name", songs: songs)

  @StateObject static var viewModel: AlbumViewModel = AlbumViewModel(album: album)

  static var previews: some View {
    AlbumView(viewModel: viewModel).environmentObject(
      PlayerViewModel()
    ).environmentObject(PinnedStore())
  }
}

extension AlbumView {
  struct AlbumInfo: View {
    var album: Album

    var body: some View {
      ScrollView {
        VStack {
          Spacer()

          LazyImage(url: URL(string: album.albumCover)) { state in
            if let image = state.image {
              image
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 300, height: 300)
                .clipShape(
                  RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .shadow(radius: 5)
                .padding(.top, 10)
            } else {
              Color("PlayerColor").frame(width: 300, height: 300)
                .cornerRadius(5)
                .padding(.top, 10)
            }
          }.padding()

          VStack {

            Text(album.name)
              .customFont(.title2)
              .fontWeight(.bold)
              .multilineTextAlignment(.center)
              .padding(.bottom, 5)

            Text(album.albumArtist)
              .customFont(.title3)
              .multilineTextAlignment(.center)
              .padding(.bottom, 10)

            Text(
              "\(album.genre.isEmpty ? "Unknown genre" : album.genre) • \(album.minYear == 0 ? "Unknown release year" : album.minYear.description)"
            )
            .customFont(.subheadline)
            .fontWeight(.medium)
          }.padding(.bottom, 20)

          Spacer()

          Text(album.info)
            .customFont(.subheadline)
            .multilineTextAlignment(.center)
            .lineSpacing(5)

          Spacer()
        }.padding()
        Spacer()
      }
    }
  }
}
