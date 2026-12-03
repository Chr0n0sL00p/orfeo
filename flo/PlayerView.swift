//
//  PlayerView.swift
//  flo
//
//  Created by rizaldy on 01/06/24.
//

import NukeUI
import SwiftUI
import UIKit

struct PlayerView: View {
  @Binding var isExpanded: Bool

  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject var albumViewModel: AlbumViewModel
  var onOpenLibraryDestination: ((LibraryDestination) -> Void)?

  @EnvironmentObject var downloadViewModel: DownloadViewModel

  @State private var offset = CGSize.zero
  @State private var isDragging = false

  @State private var showQueue = false
  @State private var showOptionsSheet = false
  @State private var showNewPlaylistAlert = false
  @State private var newPlaylistName = ""
  @State private var showDeleteAlert = false
  @StateObject private var airPlayPickerRef = AirPlayPickerRef()

  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  var body: some View {
    GeometryReader { proxy in
      let size = proxy.size
      let topSafeInset = max(proxy.safeAreaInsets.top, windowTopSafeInset)
      let bottomSafeInset = proxy.safeAreaInsets.bottom
      let imageSize: CGFloat = {
        guard size.width.isFinite, size.width > 0 else { return 0 }
        if horizontalSizeClass == .regular {
          return min(400, size.width * 0.4)
        } else {
          // Compact / narrow window (iPad vertical / Slide Over): clamp to available width
          return max(0, min(340, size.width - 40))
        }
      }()
      ZStack {
        playerBackground()
          .offset(y: offset.height)

        ZStack {
          if showQueue {
            QueueView(
              player: viewModel,
              albums: albumViewModel,
              isPresented: $showQueue,
              topSafeInset: topSafeInset,
              bottomSafeInset: bottomSafeInset
            ) { destination in
              showQueue = false
              onOpenLibraryDestination?(destination)
            }
            .environmentObject(downloadViewModel)
            .transition(.opacity.combined(with: .move(edge: .bottom)))
            .zIndex(1)
          }

          ZStack {
            if viewModel.isLyricsMode {
              LyricsView(
                viewModel: viewModel,
                showQueue: $showQueue,
                imageSize: imageSize,
                topSafeInset: topSafeInset,
                bottomSafeInset: bottomSafeInset
              ).transition(.opacity.combined(with: .move(edge: .bottom)))
            }

            if !viewModel.isLyricsMode {
              mainPlayerView(
                size: size,
                imageSize: imageSize,
                topSafeInset: topSafeInset,
                bottomSafeInset: bottomSafeInset
              ).transition(.opacity)
            }
          }
          .frame(maxHeight: .infinity)
          .overlay {
            if viewModel.isLyricsMode {
              Button {
                viewModel.toggleLyricsMode()
              } label: {
                EmptyView()
              }
              .keyboardShortcut(.escape, modifiers: [])
              .frame(width: 0, height: 0)
              .opacity(0)
            }
          }
          .onChange(of: viewModel.isLiveRadio) { isLive in
            if isLive {
              showQueue = false
            }
          }
        }
        // Same spring as the lyrics screen so open/close match its feel.
        .animation(.spring(duration: 0.3), value: showQueue)
        .offset(y: offset.height)
        .onAppear {
          albumViewModel.getArtists()
          albumViewModel.fetchAlbums()
        }
        .gesture(
          DragGesture()
            .onChanged { gesture in
              if !viewModel.isLyricsMode {
                if gesture.translation.height > 0 {
                  offset = gesture.translation
                  isDragging = true
                }
              }
            }
            .onEnded { _ in
              if offset.height > size.height / 3 {
                isExpanded = false
              }
              offset = .zero
              isDragging = false
            }
        )
      }
      .foregroundColor(.white)
      .overlay(alignment: .topTrailing) {
        if !showQueue && !viewModel.isLyricsMode {
          Button {
            isExpanded = false
          } label: {
            EmptyView()
          }
          .keyboardShortcut(.escape, modifiers: [])
          .frame(width: 0, height: 0)
          .opacity(0)
        }
      }
    }
  }

  private var windowTopSafeInset: CGFloat {
    UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap(\.windows)
      .first(where: \.isKeyWindow)?
      .safeAreaInsets.top ?? 0
  }

  private var currentNowPlayingSong: Song? {
    guard let id = viewModel.nowPlaying.id, !id.isEmpty else { return nil }
    if let match = albumViewModel.songs.first(where: { $0.id == id }) {
      return match
    }
    return Song(
      id: id,
      title: viewModel.nowPlaying.songName ?? "",
      albumId: viewModel.nowPlaying.albumId ?? "",
      albumName: viewModel.nowPlaying.albumName ?? "",
      artist: viewModel.nowPlaying.artistName ?? "",
      trackNumber: 0,
      discNumber: 0,
      bitRate: Int(viewModel.nowPlaying.bitRate),
      sampleRate: Int(viewModel.nowPlaying.sampleRate),
      suffix: viewModel.nowPlaying.suffix ?? "",
      duration: viewModel.nowPlaying.duration,
      mediaFileId: id
    )
  }

  @ViewBuilder
  private func mainPlayerView(
    size: CGSize,
    imageSize: CGFloat,
    topSafeInset: CGFloat,
    bottomSafeInset: CGFloat
  ) -> some View {
    VStack(spacing: 0) {
      // Top bar: chevron.down | context/album title | ...
      HStack {
        Button {
          isExpanded = false
        } label: {
          Image(systemName: "chevron.down")
            .font(.title3.weight(.semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }

        Spacer()

        Text(
          (viewModel.nowPlaying.contextName?.isEmpty == false
            ? viewModel.nowPlaying.contextName
            : viewModel.nowPlaying.albumName) ?? "Reproduciendo"
        )
        .font(.caption.weight(.semibold))
        .foregroundColor(.white.opacity(0.9))
        .lineLimit(1)

        Spacer()

        Button {
          showOptionsSheet = true
        } label: {
          Image(systemName: "ellipsis")
            .font(.title3.weight(.semibold))
            .foregroundColor(.white)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .disabled(viewModel.isLiveRadio)
        .opacity(viewModel.isLiveRadio ? 0.35 : 1)
      }
      .padding(.horizontal, 18)
      .padding(.top, topSafeInset + 4)

      Spacer(minLength: 8)

      albumCoverArt(imageSize: imageSize)

      Spacer(minLength: 12)

      // Track Info Row: Left-aligned Title & Artist + Trailing +/Like button
      HStack(alignment: .center, spacing: 12) {
        VStack(alignment: .leading, spacing: 4) {
          nowPlayingTrackLabel
          nowPlayingArtistLabel
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
          viewModel.toggleStar()
        } label: {
          Image(systemName: viewModel.isStarred ? "checkmark.circle.fill" : "plus.circle")
            .font(.system(size: 26))
            .foregroundColor(.white)
        }
        .disabled(viewModel.isLiveRadio)
        .opacity(viewModel.isLiveRadio ? 0.4 : 1)
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 14)

      // Progress Slider + Time & Format
      VStack(spacing: 4) {
        if viewModel.isLiveRadio {
          liveProgressBar()
        } else {
          PlayerCustomSlider(
            isMediaLoading: viewModel.isMediaLoading,
            isSeeking: $viewModel.isSeeking, value: $viewModel.progress, range: 0...1
          ) { newValue in
            viewModel.seek(to: newValue)
          }
        }

        HStack {
          Text(viewModel.isLiveRadio ? "" : viewModel.currentTimeString)
            .foregroundColor(.white.opacity(0.85))
            .customFont(.caption2)
            .frame(width: 60, alignment: .leading)

          Spacer()

          Text(
            viewModel.isLiveRadio
              ? "LIVE"
              : (viewModel.isPlayFromSource
                ? "\(viewModel.nowPlaying.suffix ?? "")   \(viewModel.nowPlaying.bitRate.description)"
                : "\(TranscodingSettings.targetFormat)   \(UserDefaultsManager.maxBitRate)")
          )
          .foregroundColor(.white.opacity(0.85))
          .customFont(.caption2)
          .fontWeight(.bold)
          .textCase(.uppercase)
          .frame(maxWidth: .infinity, alignment: .center)

          Spacer()

          Text(viewModel.isLiveRadio ? "" : viewModel.totalTimeString)
            .foregroundColor(.white.opacity(0.85))
            .customFont(.caption2)
            .frame(width: 60, alignment: .trailing)
        }
      }
      .padding(.horizontal, 24)
      .padding(.bottom, 14)

      // 5-button Playback Controls Row: Shuffle | Prev | Play Circle | Next | Repeat
      if viewModel.isLiveRadio {
        HStack {
          Spacer()
          Button {
            viewModel.isPlaying ? viewModel.pause() : viewModel.play()
          } label: {
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 28, weight: .bold))
              .foregroundColor(.black)
              .frame(width: 64, height: 64)
              .background(.white)
              .clipShape(Circle())
          }
          .disabled(viewModel.isMediaLoading)
          Spacer()
        }
        .padding(.bottom, 16)
      } else {
        HStack {
          Button {
            viewModel.shuffleCurrentQueue()
          } label: {
            Image(systemName: "shuffle")
              .font(.title3)
              .foregroundColor(viewModel.isShuffling ? .white : .white.opacity(0.55))
          }
          .frame(width: 44, height: 44)

          Spacer()

          Button {
            viewModel.prevSong()
          } label: {
            Image(systemName: "backward.fill")
              .font(.title)
              .foregroundColor(.white)
          }

          Spacer()

          Button {
            viewModel.isPlaying ? viewModel.pause() : viewModel.play()
          } label: {
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 28, weight: .bold))
              .foregroundColor(.black)
              .frame(width: 64, height: 64)
              .background(viewModel.isMediaLoading ? Color.white.opacity(0.6) : .white)
              .clipShape(Circle())
          }
          .disabled(viewModel.isMediaLoading)

          Spacer()

          Button {
            viewModel.nextSong()
          } label: {
            Image(systemName: "forward.fill")
              .font(.title)
              .foregroundColor(.white)
          }

          Spacer()

          Button {
            viewModel.setPlaybackMode()
          } label: {
            Image(systemName: viewModel.playbackMode == PlaybackMode.repeatOnce ? "repeat.1" : "repeat")
              .font(.title3)
              .foregroundColor(
                viewModel.playbackMode == PlaybackMode.defaultPlayback ? .white.opacity(0.55) : .white
              )
          }
          .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
      }

      // Bottom Utility Bar: AirPlay (left) | Lyrics + Queue (right)
      bottomControlBar(showQueue: $showQueue)
        .padding(.horizontal, 20)
        .padding(.bottom, max(bottomSafeInset, 14))
    }
    .frame(maxWidth: horizontalSizeClass == .regular ? 500 : .infinity)
    .frame(maxWidth: .infinity, alignment: .center)
    .frame(minWidth: 0)
    .sheet(isPresented: $showOptionsSheet) {
      optionsSheetView
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
    .alert("Nueva Playlist", isPresented: $showNewPlaylistAlert) {
      TextField("Nombre de la playlist", text: $newPlaylistName)
      Button("Crear") {
        if let song = currentNowPlayingSong {
          albumViewModel.createPlaylist(name: newPlaylistName, initialSong: song)
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let song = currentNowPlayingSong {
        Text("Se creará con \"\(song.title)\"")
      }
    }
    .alert("Eliminar del servidor", isPresented: $showDeleteAlert) {
      Button("Eliminar", role: .destructive) {
        if let song = currentNowPlayingSong {
          albumViewModel.deleteSongFromServer(song)
        }
      }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let song = currentNowPlayingSong {
        Text("¿Eliminar \"\(song.title)\" permanentemente del servidor?")
      }
    }
  }

  @ViewBuilder
  private var optionsSheetView: some View {
    NavigationStack {
      List {
        Section {
          HStack(spacing: 12) {
            albumCoverArt(imageSize: 48)
            VStack(alignment: .leading, spacing: 2) {
              Text(viewModel.nowPlaying.songName ?? "")
                .font(.headline)
                .lineLimit(1)
              Text("\(viewModel.nowPlaying.artistName ?? "") · \(viewModel.nowPlaying.albumName ?? "")")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
            }
          }
          .listRowBackground(Color.clear)
        }

        Section {
          Button {
            showOptionsSheet = false
            viewModel.toggleLyricsMode()
          } label: {
            Label("Letras", systemImage: "quote.bubble")
          }
          .disabled(viewModel.isLiveRadio || (viewModel.lyrics.isEmpty && viewModel.lyricsError != nil))

          Button {
            viewModel.toggleStar()
            showOptionsSheet = false
          } label: {
            Label(
              viewModel.isStarred ? "Quitar de Tus me gusta" : "Agregar a Tus me gusta",
              systemImage: viewModel.isStarred ? "heart.fill" : "heart"
            )
          }

          if let song = currentNowPlayingSong {
            Button {
              showOptionsSheet = false
              albumViewModel.startMix(from: song, playerViewModel: viewModel)
            } label: {
              Label("Hacer un Mix", systemImage: "sparkles")
            }

            Button {
              showOptionsSheet = false
              newPlaylistName = ""
              showNewPlaylistAlert = true
            } label: {
              Label("Crear playlist...", systemImage: "text.badge.plus")
            }

            if !albumViewModel.playlists.isEmpty {
              Menu {
                ForEach(albumViewModel.playlists, id: \.id) { pl in
                  Button(pl.name) {
                    albumViewModel.addSongToPlaylist(playlist: pl, song: song)
                    showOptionsSheet = false
                  }
                }
              } label: {
                Label("Agregar a playlist", systemImage: "plus.circle")
              }
            }
          }

          Button {
            showOptionsSheet = false
            showQueue = true
          } label: {
            Label("Ir a la cola", systemImage: "list.bullet")
          }

          if currentNowPlayingSong != nil {
            Button(role: .destructive) {
              showOptionsSheet = false
              showDeleteAlert = true
            } label: {
              Label("Eliminar del servidor", systemImage: "trash")
            }
          }
        }
      }
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  @ViewBuilder
  private func bottomControlBar(showQueue: Binding<Bool>) -> some View {
    let isLyricsDisabled =
      viewModel.isLiveRadio || (viewModel.lyrics.isEmpty && (viewModel.lyricsError != nil))
    let isQueueDisabled = viewModel.isLiveRadio

    HStack(spacing: 18) {
      HStack(spacing: 6) {
        AirPlayRoutePicker(
          tintColor: UIColor.white,
          activeTintColor: UIColor.white,
          pickerRef: airPlayPickerRef
        )
        .frame(width: 32, height: 32)
        .background {
          if viewModel.externalOutputName != nil {
            AirPlayActiveCircle()
          }
        }

        if let outputName = viewModel.externalOutputName {
          Button {
            airPlayPickerRef.presentPicker()
          } label: {
            Text(outputName)
              .foregroundColor(.white.opacity(0.9))
              .customFont(.caption2)
              .fontWeight(.semibold)
              .lineLimit(1)
          }
          .buttonStyle(.plain)
        }
      }

      Spacer()

      Button {
        viewModel.toggleLyricsMode()
      } label: {
        Image(systemName: "quote.bubble")
          .font(.title3)
          .foregroundColor(isLyricsDisabled ? .white.opacity(0.38) : .white)
      }
      .disabled(isLyricsDisabled)
      .frame(width: 40, height: 40)

      Button {
        if !isQueueDisabled {
          showQueue.wrappedValue.toggle()
        }
      } label: {
        Image(systemName: "list.bullet")
          .font(.title3)
          .foregroundColor(.white)
      }
      .disabled(isQueueDisabled)
      .opacity(isQueueDisabled ? 0.38 : 1)
      .frame(width: 40, height: 40)
    }
    .frame(height: 40)
  }

  @ViewBuilder
  private func playerBackground() -> some View {
    ZStack {
      if UserDefaultsManager.playerBackground == PlayerBackground.translucent {
        if let image = UIImage(contentsOfFile: viewModel.getAlbumCoverArt()) {
          Image(uiImage: image)
            .resizable()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .blur(radius: 50, opaque: true)
        } else {
          LazyImage(url: URL(string: viewModel.getAlbumCoverArt())) { state in
            if let image = state.image {
              image
                .resizable()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .blur(radius: 50, opaque: true)
            }
          }
        }

        Rectangle().fill(.thinMaterial)
      } else {
        Rectangle().fill(Color("PlayerColor"))
      }
    }
    .environment(\.colorScheme, .dark)
    .ignoresSafeArea()
  }

  private var canNavigateNowPlayingAlbum: Bool {
    !viewModel.isLiveRadio && viewModel.nowPlaying.isFromPlaylist == false
  }

  @ViewBuilder
  private var nowPlayingTrackLabel: some View {
    let songName = viewModel.nowPlaying.songName ?? ""
    let album = albumViewModel.albumForNavigation(
      id: viewModel.nowPlaying.albumId ?? "",
      name: viewModel.nowPlaying.albumName ?? "",
      artist: viewModel.nowPlaying.artistName ?? ""
    )

    let titleLabel = HStack(alignment: .center, spacing: 8) {
      Text(songName)
        .foregroundColor(.white)
        .customFont(.title3)
        .fontWeight(.bold)
        .multilineTextAlignment(.leading)
        .lineLimit(1)

      if ExplicitStatus(from: viewModel.nowPlaying.explicitStatus).isExplicit {
        ExplicitBadge(tint: .white.opacity(0.85))
      }
    }

    if canNavigateNowPlayingAlbum, let album, !songName.isEmpty {
      Button {
        onOpenLibraryDestination?(
          .album(id: album.id, name: album.name, artist: album.albumArtist)
        )
      } label: {
        titleLabel
      }
      .buttonStyle(.plain)
    } else {
      titleLabel
    }
  }

  @ViewBuilder
  private var nowPlayingArtistLabel: some View {
    let artistName = viewModel.nowPlaying.artistName ?? ""
    let artist = albumViewModel.artistForNavigation(name: artistName)

    if let artist, !artistName.isEmpty, !viewModel.isLiveRadio {
      Button {
        onOpenLibraryDestination?(.artist(id: artist.id, name: artist.name))
      } label: {
        Text(artistName)
          .foregroundColor(.white.opacity(0.8))
          .customFont(.body)
          .multilineTextAlignment(.leading)
          .lineLimit(1)
      }
      .buttonStyle(.plain)
    } else {
      Text(artistName)
        .foregroundColor(.white.opacity(0.8))
        .customFont(.body)
        .multilineTextAlignment(.leading)
        .lineLimit(1)
    }
  }

  @ViewBuilder
  private func albumCoverArt(imageSize: CGFloat) -> some View {
    albumCoverImage(imageSize: imageSize)
  }

  @ViewBuilder
  private func albumCoverImage(imageSize: CGFloat) -> some View {
    let coverArtUrl = viewModel.getAlbumCoverArt()
    if let image = UIImage(contentsOfFile: coverArtUrl) {
      Image(uiImage: image)
        .resizable()
        .aspectRatio(contentMode: .fit)
        .frame(width: imageSize, height: imageSize)
        .clipShape(
          RoundedRectangle(cornerRadius: 15, style: .continuous)
        )
    } else {
      LazyImage(url: URL(string: coverArtUrl)) { state in
        if state.isLoading {
          Color.gray.opacity(0.3)
            .frame(width: imageSize, height: imageSize)
            .clipShape(
              RoundedRectangle(cornerRadius: 15, style: .continuous)
            )
        } else {
          if let image = state.image {
            image
              .resizable()
              .aspectRatio(contentMode: .fit)
              .frame(width: imageSize, height: imageSize)
              .clipShape(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
              )
          } else if state.error != nil {
            Image("placeholder")
              .resizable()
              .aspectRatio(contentMode: .fit)
              .frame(width: imageSize, height: imageSize)
              .clipShape(
                RoundedRectangle(cornerRadius: 15, style: .continuous)
              )
          }
        }
      }
    }
  }

  @ViewBuilder
  private func liveProgressBar() -> some View {
    GeometryReader { geometry in
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.gray.opacity(0.8))
          .frame(height: 5)

        Capsule()
          .fill(Color.white)
          .frame(width: geometry.size.width, height: 4)
      }
    }
    .frame(height: 20)
  }
}

struct PlayerView_previews: PreviewProvider {
  @StateObject static var viewModel = PlayerViewModel()
  @StateObject static var albumViewModel = AlbumViewModel()
  @StateObject static var downloadViewModel = DownloadViewModel()
  @State static var isExpanded: Bool = true

  static var previews: some View {
    PlayerView(isExpanded: $isExpanded, viewModel: viewModel, albumViewModel: albumViewModel)
      .environmentObject(downloadViewModel)
  }
}

/// A shape that rounds only the top-left and top-right corners,
/// leaving the bottom edges straight so the background extends
/// fully into the bottom safe area.
struct TopRoundedRectangle: Shape {
  var cornerRadius: CGFloat

  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
    path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + cornerRadius))
    path.addQuadCurve(
      to: CGPoint(x: rect.minX + cornerRadius, y: rect.minY),
      control: CGPoint(x: rect.minX, y: rect.minY)
    )
    path.addLine(to: CGPoint(x: rect.maxX - cornerRadius, y: rect.minY))
    path.addQuadCurve(
      to: CGPoint(x: rect.maxX, y: rect.minY + cornerRadius),
      control: CGPoint(x: rect.maxX, y: rect.minY)
    )
    path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
    path.closeSubpath()
    return path
  }
}
