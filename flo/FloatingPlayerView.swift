//
//  FloatingPlayerView.swift
//  flo
//
//  Created by rizaldy on 08/06/24.
//

import NukeUI
import SwiftUI

extension View {
  @ViewBuilder
  func glassedEffect(in shape: some Shape, interactive: Bool = false) -> some View {
    if #available(iOS 26.0, *) {
      self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        .contentShape(shape)
    } else {
      self.background {
        shape.glassed()
      }
    }
  }
}

extension Shape {
  func glassed() -> some View {
    ZStack {
      Color.clear
        .background(.ultraThinMaterial)

      LinearGradient(
        gradient: Gradient(colors: [
          Color.primary.opacity(0.08),
          Color.primary.opacity(0.05),
          Color.primary.opacity(0.01),
          Color.clear,
          Color.clear,
          Color.clear,
        ]),
        startPoint: .topLeading,
        endPoint: .bottomTrailing
      )
    }
    .mask(self)
    .overlay(
      self.stroke(Color.primary.opacity(0.2), lineWidth: 0.7)
    )
  }
}

// MARK: - Compact (iPhone) — Spotify-grade gestures, zero 1s re-renders

private struct MiniPlayerProgressBar: View {
  @ObservedObject var tracker: PlaybackProgressTracker
  var accent: Color

  var body: some View {
    GeometryReader { geo in
      let safeWidth = (geo.size.width.isFinite && geo.size.width > 0) ? geo.size.width : 0
      let clamped = tracker.progress.isFinite ? min(max(tracker.progress, 0), 1) : 0
      ZStack(alignment: .leading) {
        Rectangle()
          .fill(Color.white.opacity(0.08))
        Rectangle()
          .fill(accent)
          .frame(width: safeWidth * CGFloat(clamped))
      }
    }
    .frame(height: 2.5)
  }
}

struct FloatingPlayerView: View {
  @ObservedObject var viewModel: PlayerViewModel
  var onExpand: (() -> Void)? = nil
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"
  @AppStorage(UserDefaultsKeys.orfeoMiniPlayerNextBtn) private var showNextButton = true
  @AppStorage(UserDefaultsKeys.orfeoMiniPlayerProgress) private var showProgressBar = true

  @State private var trackSwipeOffset: CGFloat = 0
  @State private var didFireSwipeHaptic: Bool = false

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    VStack(spacing: 0) {
      if showProgressBar {
        MiniPlayerProgressBar(tracker: viewModel.progressTracker, accent: accent)
      }

      HStack(spacing: 11) {
        HStack(spacing: 11) {
          OrfeoArtworkView(
            pathOrUrl: viewModel.getAlbumCoverArt(),
            size: 42,
            cornerRadius: 9,
            highPriority: true
          )
          .shadow(color: .black.opacity(0.45), radius: 4, x: 0, y: 2)

          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 6) {
              OrfeoMarqueeText(
                text: viewModel.nowPlaying.songName ?? "",
                font: .system(size: 15, weight: .semibold),
                color: Color(red: 0.96, green: 0.94, blue: 0.89),
                speed: 24,
                delay: 2.0
              )
              .frame(height: 20)

              if ExplicitStatus(from: viewModel.nowPlaying.explicitStatus).isExplicit {
                ExplicitBadge(size: .compact)
              }
            }

            HStack(spacing: 5) {
              if viewModel.isMediaFailed {
                Image(systemName: "exclamationmark.triangle.fill")
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundColor(.orange)
                Text("Error · Toca para reintentar")
                  .foregroundColor(.orange)
                  .customFont(.caption1)
                  .lineLimit(1)
              } else {
                if let outputName = viewModel.externalOutputName, !outputName.isEmpty {
                  Image(systemName: "airplayaudio")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(accent)
                }

                Text(viewModel.nowPlaying.artistName ?? "")
                  .foregroundColor(Color(red: 0.58, green: 0.55, blue: 0.50))
                  .customFont(.caption1)
                  .lineLimit(1)
              }
            }
          }

          Spacer(minLength: 4)
        }
        .offset(x: trackSwipeOffset)
        .contentShape(Rectangle())
        .onTapGesture {
          OrfeoHaptics.light()
          onExpand?()
        }
        .gesture(
          DragGesture(minimumDistance: 14)
            .onChanged { gesture in
              let dx = gesture.translation.width
              let dy = gesture.translation.height
              if abs(dx) > abs(dy) * 1.25 {
                let damped = min(max(dx * 0.55, -72), 72)
                trackSwipeOffset = damped
                if abs(damped) >= 40 && !didFireSwipeHaptic {
                  didFireSwipeHaptic = true
                  OrfeoHaptics.light()
                } else if abs(damped) < 35 && didFireSwipeHaptic {
                  didFireSwipeHaptic = false
                }
              }
            }
            .onEnded { gesture in
              let dx = gesture.translation.width
              let dy = gesture.translation.height
              let currentOffset = trackSwipeOffset
              didFireSwipeHaptic = false
              withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
                trackSwipeOffset = 0
              }
              if dy < -26 && abs(dy) > abs(dx) {
                OrfeoHaptics.light()
                onExpand?()
                return
              }
              if abs(dx) > abs(dy) * 1.25 && abs(currentOffset) >= 38 {
                if dx < 0 {
                  viewModel.nextSong()
                } else {
                  viewModel.prevSong()
                }
              }
            }
        )

        HStack(spacing: 14) {
          if !viewModel.isLiveRadio {
            Button {
              OrfeoHaptics.selection()
              viewModel.toggleStar()
            } label: {
              Image(systemName: viewModel.isStarred ? "heart.fill" : "heart")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(viewModel.isStarred ? accent : Color(red: 0.72, green: 0.69, blue: 0.63))
                .scaleEffect(viewModel.isStarred ? 1.08 : 1.0)
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: viewModel.isStarred)
            }
            .buttonStyle(.plain)
          }

          if viewModel.isMediaLoading {
            ProgressView()
              .progressViewStyle(CircularProgressViewStyle(tint: accent))
              .scaleEffect(0.75)
          } else if viewModel.isMediaFailed {
            Button {
              OrfeoHaptics.medium()
              viewModel.retryCurrentTrack()
            } label: {
              Image(systemName: "arrow.clockwise")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(.orange)
            }
            .buttonStyle(.plain)
          } else {
            Button {
              OrfeoHaptics.light()
              viewModel.isPlaying ? viewModel.pause() : viewModel.play()
            } label: {
              Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 19, weight: .semibold))
                .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
            }
            .buttonStyle(.plain)
          }

          if showNextButton {
            Button {
              OrfeoHaptics.light()
              viewModel.nextSong()
            } label: {
              Image(systemName: "forward.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(accent)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.trailing, 2)
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 9)
    }
    .background(surface.opacity(0.97))
    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 18, style: .continuous)
        .stroke(accent.opacity(0.28), lineWidth: 0.9)
    )
    .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    .shadow(color: .black.opacity(0.55), radius: 16, x: 0, y: 8)
    .padding(.horizontal, 12)
  }
}

// MARK: - Pad / macCatalyst — 3-column redesign (68pt tall, ~720 max width)

enum FloatingPlayerPanel: Equatable {
  case lyrics
  case queue
}

struct PadFloatingPlayerView: View {
  @ObservedObject var viewModel: PlayerViewModel
  @Binding var activePanel: FloatingPlayerPanel?
  @ObservedObject var albumViewModel: AlbumViewModel
  @ObservedObject var pins: PinnedStore
  var onOpenLibraryDestination: ((LibraryDestination) -> Void)?

  @State private var isCenterHovering = false
  @State private var isVolumeOverlayVisible = false
  @State private var centerHoverDismissTask: Task<Void, Never>?
  @State private var volumeDismissTask: Task<Void, Never>?

  private func scheduleCenterHoverDismiss() {
    centerHoverDismissTask?.cancel()
    centerHoverDismissTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 5_000_000_000)
      guard !Task.isCancelled else { return }
      guard !viewModel.isSeeking else { return }
      isCenterHovering = false
    }
  }

  private func cancelCenterHoverDismiss() {
    centerHoverDismissTask?.cancel()
    centerHoverDismissTask = nil
  }

  private func scheduleVolumeDismiss() {
    volumeDismissTask?.cancel()
    volumeDismissTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 5_000_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(.easeInOut(duration: 0.18)) {
        isVolumeOverlayVisible = false
      }
    }
  }

  private func cancelVolumeDismiss() {
    volumeDismissTask?.cancel()
    volumeDismissTask = nil
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
    ZStack {
      // Base 3-column layout (glassed background sits behind)
      HStack(spacing: 0) {
        // Column 1: transport (left) — fixed compact width
        transportColumn
          .padding(.leading, 14)
          .padding(.trailing, 10)

        Divider().opacity(0.12).frame(height: 44)

        // Column 2: center (flexible)
        centerColumn
          .frame(maxWidth: .infinity)
          .padding(.horizontal, 12)
          .onHover { hovering in
            isCenterHovering = hovering
            if hovering {
              scheduleCenterHoverDismiss()
            } else {
              cancelCenterHoverDismiss()
            }
          }
          .onChange(of: isCenterHovering) { hovering in
            if hovering {
              scheduleCenterHoverDismiss()
            } else {
              cancelCenterHoverDismiss()
            }
          }

        Divider().opacity(0.12).frame(height: 44)

        // Column 3: right controls (fixed width, ~248 for 6 buttons)
        rightColumn
          .frame(width: 248)
          .padding(.leading, 10)
          .padding(.trailing, 14)
          .onHover { hovering in
            if !hovering {
              withAnimation(.easeInOut(duration: 0.18)) {
                isVolumeOverlayVisible = false
              }
              cancelVolumeDismiss()
            } else if isVolumeOverlayVisible {
              scheduleVolumeDismiss()
            }
          }
          .onChange(of: isVolumeOverlayVisible) { visible in
            if visible {
              scheduleVolumeDismiss()
            } else {
              cancelVolumeDismiss()
            }
          }
      }
      .frame(height: 68)
      .padding(.vertical, 4)
    }
    .contentShape(shape)
    .glassedEffect(in: shape)
    .clipShape(shape)
    #if !targetEnvironment(macCatalyst)
      .shadow(color: .black.opacity(0.15), radius: 16, x: 0, y: 6)
      .shadow(color: .black.opacity(0.05), radius: 4, x: 0, y: 2)
    #endif
    .padding(.horizontal, 16)
    .padding(.top, 6)
    .overlay(alignment: .topTrailing) {
      Button {
        viewModel.destroyPlayerAndQueue()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 10, weight: .bold))
          .foregroundColor(.primary.opacity(0.85))
          .frame(width: 24, height: 24)
          .background(Color(.secondarySystemBackground))
          .clipShape(Circle())
          .overlay(Circle().stroke(Color.primary.opacity(0.12), lineWidth: 0.6))
      }
      .buttonStyle(.plain)
      .contentShape(Circle())
      .padding(.top, 3)
      .padding(.trailing, 8)
      .zIndex(999)
      .accessibilityLabel("Stop playback")
    }
    .zIndex(999)
    .onDisappear {
      cancelCenterHoverDismiss()
      cancelVolumeDismiss()
    }
    .onChange(of: viewModel.progressTracker.isSeeking) { seeking in
      if seeking {
        cancelCenterHoverDismiss()
      } else if isCenterHovering {
        scheduleCenterHoverDismiss()
      }
    }
    .onChange(of: viewModel.playbackVolume) { _ in
      if isVolumeOverlayVisible {
        scheduleVolumeDismiss()
      }
    }
  }

  // MARK: Column 1 — Transport

  private var transportColumn: some View {
    HStack(spacing: 8) {
      Button {
        viewModel.shuffleCurrentQueue()
      } label: {
        Image(systemName: "shuffle")
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(viewModel.isShuffling ? Color.accentColor : Color.primary.opacity(0.9))
          .frame(width: 28, height: 28)
          .background(viewModel.isShuffling ? Color.accentColor.opacity(0.14) : Color.clear)
          .clipShape(Circle())
      }
      .buttonStyle(.plain)

      Button {
        viewModel.prevSong()
      } label: {
        Image(systemName: "backward.fill")
          .font(.system(size: 15, weight: .semibold))
          .foregroundColor(.primary)
          .frame(width: 28, height: 28)
      }
      .buttonStyle(.plain)

      Button {
        viewModel.isPlaying ? viewModel.pause() : viewModel.play()
      } label: {
        Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
          .font(.system(size: 22, weight: .semibold))
          .symbolRenderingMode(.hierarchical)
          .foregroundColor(.primary)
          .frame(width: 36, height: 36)
          .background(Color.primary.opacity(0.08))
          .clipShape(Circle())
      }
      .buttonStyle(.plain)
      .opacity(viewModel.isMediaFailed ? 0.35 : 1)

      Button {
        viewModel.nextSong()
      } label: {
        Image(systemName: "forward.fill")
          .font(.system(size: 15, weight: .semibold))
          .foregroundColor(.primary)
          .frame(width: 28, height: 28)
      }
      .buttonStyle(.plain)

      Button {
        viewModel.setPlaybackMode()
      } label: {
        ZStack(alignment: .topTrailing) {
          Image(systemName: "repeat")
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(viewModel.playbackMode == PlaybackMode.defaultPlayback ? Color.primary.opacity(0.9) : Color.accentColor)
            .frame(width: 28, height: 28)
            .background(viewModel.playbackMode == PlaybackMode.defaultPlayback ? Color.clear : Color.accentColor.opacity(0.14))
            .clipShape(Circle())

          if viewModel.playbackMode == PlaybackMode.repeatOnce {
            Text("1")
              .font(.system(size: 7, weight: .bold))
              .foregroundColor(.white)
              .frame(width: 11, height: 11)
              .background(Color.accentColor)
              .clipShape(Circle())
              .offset(x: 3, y: -1)
          }
        }
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: Column 2 — Center (cover + title/artist + progress, hover-overlay seek)

  private var centerColumn: some View {
    ZStack {
      // Base content + small bar (visible when not hovering)
      VStack(alignment: .leading, spacing: 6) {
        HStack(spacing: 10) {
          OrfeoArtworkView(
            pathOrUrl: viewModel.getAlbumCoverArt(),
            size: 48,
            cornerRadius: 8,
            highPriority: true
          )
          .shadow(color: .black.opacity(0.12), radius: 2, x: 0, y: 1)

          VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .center, spacing: 5) {
              Text(viewModel.nowPlaying.songName ?? "")
                .foregroundColor(.accent)
                .customFont(.callout)
                .fontWeight(.bold)
                .lineLimit(1)
              if ExplicitStatus(from: viewModel.nowPlaying.explicitStatus).isExplicit {
                ExplicitBadge(size: .compact)
              }
            }
            Text(viewModel.nowPlaying.artistName ?? "")
              .customFont(.caption1)
              .foregroundColor(.primary.opacity(0.7))
              .lineLimit(1)
          }
          Spacer(minLength: 0)
        }

        // Small progress bar (always visible on iPad; on Mac hidden while hover overlay shows)
        if !isCenterHovering {
          PadProgressBar(viewModel: viewModel, height: 4, thumbVisible: false, useIsSeeking: true)
            .frame(height: 8)
        } else {
          // Reserve same height so layout does not jump when overlay appears
          Color.clear.frame(height: 8)
        }
      }
      .opacity(isCenterHovering ? 0.18 : 1)

      // Hover overlay — expanded seekable bar covering the content area (Catalyst only)
      if isCenterHovering {
        VStack(spacing: 6) {
          PadProgressBar(viewModel: viewModel, height: 6, thumbVisible: true, useIsSeeking: true)
            .frame(height: 16)
          PadProgressTimeRow(tracker: viewModel.progressTracker)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.8))
      }
    }
    .animation(.easeInOut(duration: 0.16), value: isCenterHovering)
    // Keep small bar draggable even when not hovering (iPad) — the ZStack handles hover vs not.
    // For accessibility: if CenterHovering false, the PadProgressBar inside VStack is still draggable.
  }

  // MARK: Column 3 — Right (lyrics/queue/like/AirPlay/volume)

  private var rightColumn: some View {
    ZStack {
      if isVolumeOverlayVisible {
        // Volume overlay: slider LEFT of speaker so speaker stays in place
        HStack(spacing: 8) {
          PadVolumeSlider(viewModel: viewModel)
            .frame(maxWidth: .infinity)

          Button {
            viewModel.toggleMute()
          } label: {
            Image(systemName: volumeIconName)
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(volumeIconColor)
              .frame(width: 32, height: 32)
              .background(Color.primary.opacity(0.04))
              .clipShape(Circle())
          }
          .buttonStyle(.plain)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
      } else {
        HStack(spacing: 6) {
          nowPlayingMenu

          Button {
            togglePanel(.lyrics)
          } label: {
            Image(systemName: activePanel == .lyrics ? "quote.bubble.fill" : "quote.bubble")
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(activePanel == .lyrics ? Color.accentColor : Color.primary.opacity(0.88))
              .frame(width: 32, height: 32)
              .background(activePanel == .lyrics ? Color.accentColor.opacity(0.14) : Color.clear)
              .clipShape(Circle())
          }
          .buttonStyle(.plain)

          Button {
            togglePanel(.queue)
          } label: {
            Image(systemName: "list.bullet")
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(activePanel == .queue ? Color.accentColor : Color.primary.opacity(0.88))
              .frame(width: 32, height: 32)
              .background(activePanel == .queue ? Color.accentColor.opacity(0.14) : Color.clear)
              .clipShape(Circle())
          }
          .buttonStyle(.plain)

          Button {
            viewModel.toggleStar()
          } label: {
            Image(systemName: viewModel.isStarred ? "heart.fill" : "heart")
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(viewModel.isStarred ? Color.red : Color.primary.opacity(0.88))
              .frame(width: 32, height: 32)
              .background(viewModel.isStarred ? Color.red.opacity(0.12) : Color.clear)
              .clipShape(Circle())
          }
          .buttonStyle(.plain)
          .disabled(viewModel.isLiveRadio)
          .opacity(viewModel.isLiveRadio ? 0.35 : 1)

          AirPlayRoutePicker(
            tintColor: isExternalRouteActive ? UIColor.systemBlue : UIColor.label,
            activeTintColor: UIColor.systemBlue
          )
            .frame(width: 30, height: 30)
            .frame(width: 32, height: 32)
            .background(Color.primary.opacity(0.04))
            .clipShape(Circle())

          Button {
            if isVolumeOverlayVisible {
              viewModel.toggleMute()
            } else {
              withAnimation(.easeInOut(duration: 0.18)) {
                isVolumeOverlayVisible = true
              }
            }
          } label: {
            Image(systemName: volumeIconName)
              .font(.system(size: 15, weight: .semibold))
              .foregroundColor(volumeIconColor)
              .frame(width: 32, height: 32)
              .background(Color.primary.opacity(0.04))
              .clipShape(Circle())
          }
          .buttonStyle(.plain)
        }
        .transition(.opacity.combined(with: .scale(scale: 0.98)))
      }
    }
    .animation(.easeInOut(duration: 0.18), value: isVolumeOverlayVisible)
  }

  private var volumeIconName: String {
    let v = viewModel.playbackVolume
    if v < 0.01 { return "speaker.slash.fill" }
    if v < 0.33 { return "speaker.wave.1.fill" }
    if v < 0.66 { return "speaker.wave.2.fill" }
    return "speaker.wave.3.fill"
  }

  private var volumeIconColor: Color {
    viewModel.playbackVolume < 0.01 ? Color.red.opacity(0.9) : Color.primary.opacity(0.88)
  }

  private var isExternalRouteActive: Bool {
    guard let name = viewModel.externalOutputName else { return false }
    return !name.isEmpty
  }

  private func togglePanel(_ panel: FloatingPlayerPanel) {
    withAnimation(.spring(duration: 0.26, bounce: 0.08)) {
      if activePanel == panel {
        activePanel = nil
      } else {
        activePanel = panel
      }
    }
  }

  // MARK: Now-playing context menu (beside lyrics)

  private var nowPlayingAlbumId: String { viewModel.nowPlaying.albumId ?? "" }
  private var nowPlayingAlbumName: String { viewModel.nowPlaying.albumName ?? "" }
  private var nowPlayingArtistName: String { viewModel.nowPlaying.artistName ?? "" }

  private var resolvedAlbum: Album? {
    albumViewModel.albumForNavigation(
      id: nowPlayingAlbumId, name: nowPlayingAlbumName, artist: nowPlayingArtistName)
  }

  private var resolvedArtist: Artist? {
    let name = nowPlayingArtistName
    guard !name.isEmpty else { return nil }
    return albumViewModel.artistForNavigation(name: name)
  }

  private var nowPlayingAlbumPin: PinnedItem {
    if let album = resolvedAlbum {
      return PinnedItem(album: album)
    }
    return PinnedItem(
      kind: .album, refId: nowPlayingAlbumId, name: nowPlayingAlbumName,
      subtitle: nowPlayingArtistName)
  }

  @ViewBuilder
  private var nowPlayingMenu: some View {
    Menu {
      if !viewModel.isLiveRadio {
        if let album = resolvedAlbum {
          Button {
            onOpenLibraryDestination?(
              .album(id: album.id, name: album.name, artist: album.albumArtist))
          } label: {
            Label("Go to Album", systemImage: "square.grid.2x2")
          }
        }
        if let artist = resolvedArtist {
          Button {
            onOpenLibraryDestination?(.artist(id: artist.id, name: artist.name))
          } label: {
            Label("Go to Artist", systemImage: "music.mic")
          }
        }
        let pin = nowPlayingAlbumPin
        if !pin.refId.isEmpty || !pin.name.isEmpty {
          Divider()
          Button {
            pins.toggle(pin)
          } label: {
            Label(
              PinnedKind.album.toggleTitle(pinned: pins.isPinned(pin)),
              systemImage: pins.isPinned(pin) ? "pin.slash" : "pin")
          }
        }
      }
    } label: {
      Image(systemName: "ellipsis")
        .font(.system(size: 15, weight: .semibold))
        .foregroundColor(Color.primary.opacity(0.88))
        .frame(width: 32, height: 32)
        .background(Color.primary.opacity(0.04))
        .clipShape(Circle())
    }
    .disabled(viewModel.isLiveRadio)
    .opacity(viewModel.isLiveRadio ? 0.35 : 1)
  }
}

// MARK: - Reusable seek/volume bars (finite-safe, guarded like PlayerCustomSlider)

private struct PadProgressTimeRow: View {
  @ObservedObject var tracker: PlaybackProgressTracker

  var body: some View {
    HStack {
      Text(tracker.currentTimeString)
        .customFont(.caption2)
        .foregroundColor(.secondary)
      Spacer()
      Text(tracker.totalTimeString)
        .customFont(.caption2)
        .foregroundColor(.secondary)
    }
  }
}

private struct PadProgressBar: View {
  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject private var tracker: PlaybackProgressTracker
  var height: CGFloat
  var thumbVisible: Bool
  var useIsSeeking: Bool

  @State private var tempProgress: Double = 0

  init(viewModel: PlayerViewModel, height: CGFloat, thumbVisible: Bool, useIsSeeking: Bool) {
    self.viewModel = viewModel
    self._tracker = ObservedObject(wrappedValue: viewModel.progressTracker)
    self.height = height
    self.thumbVisible = thumbVisible
    self.useIsSeeking = useIsSeeking
  }

  var body: some View {
    GeometryReader { geo in
      let safeWidth: CGFloat = (geo.size.width.isFinite && geo.size.width > 0) ? geo.size.width : 0
      let progress: Double = tracker.isSeeking && useIsSeeking ? tempProgress : tracker.progress
      let clamped: Double = min(max(progress, 0), 1)
      let normalized: CGFloat = {
        guard clamped.isFinite else { return 0 }
        return CGFloat(min(max(clamped, 0), 1))
      }()
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.primary.opacity(0.14))
          .frame(height: height)

        Capsule()
          .fill(Color.accentColor)
          .frame(width: normalized * safeWidth, height: height)

        if thumbVisible || tracker.isSeeking {
          Circle()
            .fill(Color.accentColor)
            .frame(width: 12, height: 12)
            .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
            .offset(x: normalized * safeWidth - 6)
            .opacity(viewModel.isLiveRadio ? 0 : 1)
        } else {
          Circle()
            .fill(Color.accentColor)
            .frame(width: 7, height: 7)
            .offset(x: normalized * safeWidth - 3.5)
            .opacity(viewModel.isLiveRadio ? 0 : (tracker.isSeeking ? 0 : 0.95))
        }
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { g in
            guard !viewModel.isLiveRadio else { return }
            guard safeWidth > 0 else { return }
            let raw = Double(g.location.x / safeWidth)
            guard raw.isFinite else { return }
            let clampedRaw = min(max(raw, 0), 1)
            guard clampedRaw.isFinite else { return }
            tempProgress = clampedRaw
            viewModel.isSeeking = true
          }
          .onEnded { g in
            guard !viewModel.isLiveRadio else { viewModel.isSeeking = false; return }
            guard safeWidth > 0 else { viewModel.isSeeking = false; return }
            let raw = Double(g.location.x / safeWidth)
            guard raw.isFinite else { viewModel.isSeeking = false; return }
            let clampedRaw = min(max(raw, 0), 1)
            guard clampedRaw.isFinite else { viewModel.isSeeking = false; return }
            viewModel.isSeeking = false
            viewModel.seek(to: clampedRaw)
          }
      )
    }
  }
}

private struct PadVolumeSlider: View {
  @ObservedObject var viewModel: PlayerViewModel
  @State private var isDragging = false
  @State private var tempVolume: Float = 1.0

  var body: some View {
    GeometryReader { geo in
      let safeWidth: CGFloat = (geo.size.width.isFinite && geo.size.width > 0) ? geo.size.width : 0
      let displayVolume: Float = isDragging ? tempVolume : viewModel.playbackVolume
      let clamped: CGFloat = CGFloat(min(max(displayVolume, 0), 1))
      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.primary.opacity(0.14))
          .frame(height: 4)
        Capsule()
          .fill(Color.accentColor)
          .frame(width: clamped * safeWidth, height: 4)
        Circle()
          .fill(Color.accentColor)
          .frame(width: 12, height: 12)
          .shadow(color: .black.opacity(0.18), radius: 2, x: 0, y: 1)
          .offset(x: clamped * safeWidth - 6)
      }
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { g in
            guard safeWidth > 0 else { return }
            let raw = Float(g.location.x / safeWidth)
            guard raw.isFinite else { return }
            let clampedRaw = min(max(raw, 0), 1)
            tempVolume = clampedRaw
            isDragging = true
            viewModel.setPlaybackVolume(clampedRaw)
          }
          .onEnded { g in
            guard safeWidth > 0 else { isDragging = false; return }
            let raw = Float(g.location.x / safeWidth)
            guard raw.isFinite else { isDragging = false; return }
            let clampedRaw = min(max(raw, 0), 1)
            viewModel.setPlaybackVolume(clampedRaw)
            isDragging = false
          }
      )
    }
    .frame(height: 16)
  }
}

struct FloatingMusicPlayerView_previews: PreviewProvider {
  @StateObject static var viewModel = PlayerViewModel()

  static var previews: some View {
    Group {
      FloatingPlayerView(viewModel: viewModel)
      PadFloatingPlayerView(
        viewModel: viewModel, activePanel: .constant(nil),
        albumViewModel: AlbumViewModel(), pins: PinnedStore(),
        onOpenLibraryDestination: nil
      )
      .previewDisplayName("Pad 3-col")
        .padding(.vertical, 20)
        .background(Color.gray.opacity(0.12))
      PadFloatingPlayerView(
        viewModel: viewModel, activePanel: .constant(.queue),
        albumViewModel: AlbumViewModel(), pins: PinnedStore(),
        onOpenLibraryDestination: nil
      )
      .previewDisplayName("Pad queue active")
        .padding(.vertical, 20)
        .background(Color.gray.opacity(0.12))
    }
  }
}
