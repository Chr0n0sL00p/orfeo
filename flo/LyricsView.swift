//
//  LyricsView.swift
//  flo
//
//  Created by rizaldy on 02/02/26.
//

import NukeUI
import SwiftUI

private struct LyricsSynchronizedList: View {
  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject var tracker: PlaybackProgressTracker
  @State private var lastManualScrollAt: Date = .distantPast

  var isPlainLyrics: Bool {
    viewModel.lyrics.count == 1
  }

  var body: some View {
    ScrollViewReader { proxy in
      ScrollView(.vertical, showsIndicators: false) {
        LazyVStack(spacing: 20) {
          Spacer().frame(height: 24)
          ForEach(Array(viewModel.lyrics.enumerated()), id: \.element.id) { index, line in
            LyricLineView(
              text: line.text,
              isCurrentLine: index == tracker.currentLyricsLineIndex,
              isPastLine: index < tracker.currentLyricsLineIndex,
              isPlainLyrics: isPlainLyrics
            )
            .id(index)
            .onTapGesture {
              guard !isPlainLyrics, viewModel.nowPlaying.duration > 0 else { return }
              OrfeoHaptics.light()
              lastManualScrollAt = .distantPast
              let progress = line.timestamp / viewModel.nowPlaying.duration
              viewModel.seek(to: progress)
              viewModel.play()
            }
          }

          Spacer().frame(height: 220)
        }
        .padding(.horizontal, 30)
      }
      .simultaneousGesture(
        DragGesture(minimumDistance: 10)
          .onChanged { _ in
            lastManualScrollAt = Date()
          }
      )
      .mask(
        VStack(spacing: 0) {
          LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom)
            .frame(height: 28)
          Rectangle().fill(Color.black)
          LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
            .frame(height: 44)
        }
      )
      .onAppear {
        guard !isPlainLyrics else { return }
        guard tracker.currentLyricsLineIndex >= 0 else { return }

        proxy.scrollTo(tracker.currentLyricsLineIndex, anchor: .center)
      }
      .onChange(of: tracker.currentLyricsLineIndex) { newIndex in
        guard !isPlainLyrics else { return }
        guard newIndex >= 0 else { return }
        // Don't fight the user if they manually scrolled within the last 4 seconds
        guard Date().timeIntervalSince(lastManualScrollAt) > 4.0 else { return }

        withAnimation(.easeInOut(duration: 0.45)) {
          proxy.scrollTo(newIndex, anchor: .center)
        }
      }
    }
  }
}

private struct LyricsTransportScrubber: View {
  @ObservedObject var viewModel: PlayerViewModel
  @ObservedObject var tracker: PlaybackProgressTracker
  let accent: Color

  var body: some View {
    VStack(spacing: 4) {
      PlayerCustomSlider(
        isMediaLoading: viewModel.isMediaLoading,
        isSeeking: $tracker.isSeeking,
        value: $tracker.progress,
        accentColor: accent,
        range: 0...1
      ) { newValue in
        viewModel.seek(to: newValue)
      }

      HStack {
        Text(tracker.currentTimeString)
          .foregroundColor(.white.opacity(0.75))
          .customFont(.caption2)
          .monospacedDigit()
        Spacer()
        Text(tracker.totalTimeString)
          .foregroundColor(.white.opacity(0.75))
          .customFont(.caption2)
          .monospacedDigit()
      }
    }
    .padding(.horizontal, 24)
  }
}

struct LyricsView: View {
  @ObservedObject var viewModel: PlayerViewModel
  @Binding var showQueue: Bool
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  let imageSize: CGFloat
  let topSafeInset: CGFloat
  let bottomSafeInset: CGFloat

  var body: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)

    VStack(spacing: 0) {
      HStack(spacing: 14) {
        OrfeoArtworkView(
          pathOrUrl: viewModel.getAlbumCoverArt(),
          size: 56,
          cornerRadius: 10,
          contentMode: .fit,
          highPriority: true
        )

        VStack(alignment: .leading, spacing: 4) {
          HStack(alignment: .center, spacing: 6) {
            Text(viewModel.nowPlaying.songName ?? "")
              .foregroundColor(.white)
              .customFont(.body)
              .fontWeight(.bold)
              .lineLimit(1)

            if ExplicitStatus(from: viewModel.nowPlaying.explicitStatus).isExplicit {
              ExplicitBadge(tint: .white.opacity(0.85), size: .compact)
            }
          }

          Text(viewModel.nowPlaying.artistName ?? "")
            .foregroundColor(.white.opacity(0.7))
            .customFont(.subheadline)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        Button {
          OrfeoHaptics.light()
          viewModel.toggleLyricsMode()
        } label: {
          Image(systemName: "chevron.down")
            .font(.title3.weight(.semibold))
            .foregroundColor(.white)
            .padding(.vertical, 8)
            .padding(.horizontal, 12)
            .background(.white.opacity(0.15))
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.25), radius: 6, x: 0, y: 3)
        }
        .keyboardShortcut(.escape, modifiers: [])
      }
      .padding(.horizontal, 26)
      .padding(.top, topSafeInset + 8)
      .padding(.bottom, 14)
      .onTapGesture {
        viewModel.toggleLyricsMode()
      }

      if viewModel.isLoadingLyrics {
        Spacer()
        ProgressView()
          .scaleEffect(1.4)
          .tint(accent)
        Spacer()
      } else if let error = viewModel.lyricsError {
        Spacer()
        VStack(spacing: 16) {
          Text(error)
            .foregroundColor(.white.opacity(0.7))
            .multilineTextAlignment(.center)
        }
        Spacer()
      } else if viewModel.lyrics.isEmpty {
        Spacer()
        VStack(spacing: 16) {
          Text("No hay letras disponibles").foregroundColor(.white.opacity(0.7))
        }
        Spacer()
      } else {
        LyricsSynchronizedList(viewModel: viewModel, tracker: viewModel.progressTracker)
      }

      VStack(spacing: 10) {
        if !viewModel.isLiveRadio {
          LyricsTransportScrubber(viewModel: viewModel, tracker: viewModel.progressTracker, accent: accent)
        }

        HStack(spacing: 0) {
          Button {
            OrfeoHaptics.light()
            viewModel.toggleLyricsMode()
          } label: {
            Image(systemName: "quote.bubble.fill")
              .font(.title3)
              .foregroundColor(accent)
          }
          .frame(width: 44, height: 44)

          Spacer(minLength: 0)

          Button {
            OrfeoHaptics.light()
            viewModel.prevSong()
          } label: {
            Image(systemName: "backward.fill")
              .font(.title3)
              .foregroundColor(.white)
          }
          .frame(width: 44, height: 44)

          Spacer(minLength: 0)

          Button {
            OrfeoHaptics.light()
            viewModel.isPlaying ? viewModel.pause() : viewModel.play()
          } label: {
            Image(systemName: viewModel.isPlaying ? "pause.fill" : "play.fill")
              .font(.system(size: 20, weight: .bold))
              .foregroundColor(.black)
              .frame(width: 48, height: 48)
              .background(.white)
              .clipShape(Circle())
          }
          .frame(width: 48, height: 48)

          Spacer(minLength: 0)

          Button {
            OrfeoHaptics.light()
            viewModel.nextSong()
          } label: {
            Image(systemName: "forward.fill")
              .font(.title3)
              .foregroundColor(.white)
          }
          .frame(width: 44, height: 44)

          Spacer(minLength: 0)

          Button {
            OrfeoHaptics.light()
            showQueue.toggle()
          } label: {
            Image(systemName: "list.bullet")
              .font(.title3)
              .foregroundColor(.white)
          }
          .frame(width: 44, height: 44)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, max(bottomSafeInset, 12))
      }
      .padding(.top, 8)
      .background(
        LinearGradient(
          colors: [.clear, .black.opacity(0.42)],
          startPoint: .top,
          endPoint: .bottom
        )
        .ignoresSafeArea(edges: .bottom)
      )
    }
  }
}

struct LyricLineView: View, Equatable {
  let text: String

  let isCurrentLine: Bool
  let isPastLine: Bool
  let isPlainLyrics: Bool

  static func == (lhs: LyricLineView, rhs: LyricLineView) -> Bool {
    lhs.text == rhs.text
      && lhs.isCurrentLine == rhs.isCurrentLine
      && lhs.isPastLine == rhs.isPastLine
      && lhs.isPlainLyrics == rhs.isPlainLyrics
  }

  var body: some View {
    Text(text)
      .foregroundColor(
        isCurrentLine ? .white : (isPastLine ? .white.opacity(0.32) : .white.opacity(0.55))
      )
      .customFont(.title)
      .fontWeight(.semibold)
      .multilineTextAlignment(.leading)
      .frame(maxWidth: .infinity, alignment: .leading)
      .lineSpacing(6)
      .scaleEffect(isCurrentLine && !isPlainLyrics ? 1.03 : 1.0, anchor: .leading)
      .animation(.easeInOut(duration: 0.28), value: isCurrentLine)
  }
}
