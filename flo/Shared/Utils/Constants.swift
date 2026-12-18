//
//  Constants.swift
//  flo
//
//  Created by rizaldy on 06/06/24.
//

import Combine
import Foundation
import Nuke
import NukeUI
import SwiftUI
import UIKit

enum API {
  static let NDAuthHeader = "X-ND-Authorization"

  enum NDEndpoint {
    static let login = "/auth/login"
    static let getAlbum = "/api/album"
    static let getArtists = "/api/artist"
    static let getPlaylists = "/api/playlist"
    static let getSong = "/api/song"
    static let getGenre = "/api/genre"
    static let shareAlbum = "/api/share"
    static let listenBrainzLink = "/api/listenbrainz/link"
    static let lastFMLink = "/api/lastfm/link"
  }

  enum SubsonicEndpoint {
    static let stream = "/rest/stream"
    static let coverArt = "/rest/getCoverArt"
    static let albuminfo = "/rest/getAlbumInfo"
    static let scanStatus = "/rest/getScanStatus"
    static let download = "/rest/download"
    static let scrobble = "/rest/scrobble"
    static let radios = "/rest/getInternetRadioStations"
    static let similarSongs = "/rest/getSimilarSongs2"
    static let topSongs = "/rest/getTopSongs"
    static let star = "/rest/star"
    static let unstar = "/rest/unstar"
    static let getStarred2 = "/rest/getStarred2"
    static let getAlbumList2 = "/rest/getAlbumList2"
    static let createPlaylist = "/rest/createPlaylist"
    static let updatePlaylist = "/rest/updatePlaylist"
    static let startScan = "/rest/startScan"
  }
}

enum PlaybackMode {
  static let defaultPlayback = "default"
  static let repeatAlbum = "repeatAlbum"
  static let repeatOnce = "repeatOnce"
}

enum AppMeta {
  static let name = "flo"
  static let identifier = "net.faultables.flo"
  static let subsonicApiVersion = "1.16.1"  // FIXME: should we respect the subsonic-response?
}

enum UserDefaultsKeys {
  static let serverURL = "serverURL"
  static let queueActiveIdx = "queueActiveIdx"
  static let nowPlayingProgress = "nowPlayingProgress"
  static let playbackMode = "playbackMode"
  static let isShuffling = "isShuffling"
  static let enableDebug = "enableDebug"
  static let enableMaxBitRate = "enableMaxBitRate"
  static let playerBackground = "playerBackground"
  static let saveLoginInfo = "saveLoginInfo"
  static let LRCLIBServerURL = "LRCLIBServerURL"
  static let streamCacheMaxSize = "streamCacheMaxSize"
  static let pinnedAlbums = "pinnedAlbums"
  static let pinnedItems = "pinnedItems"
  static let libraryViewV2 = "libraryViewV2"
  static let playbackVolume = "playbackVolume"
  static let uiFontScale = "uiFontScale"
  static let equalizerPreset = "equalizerPreset"
  static let crossfadeDuration = "crossfadeDuration"
}

enum KeychainKeys {
  // On iOS the app has historically shipped with this fixed service name; keep it
  // to avoid logging existing users out on upgrade. On Mac Catalyst the keychain
  // is namespaced by app bundle id, so use that to ensure writes succeed.
  #if targetEnvironment(macCatalyst)
    static let service = Bundle.main.bundleIdentifier ?? AppMeta.identifier
  #else
    static let service = AppMeta.identifier
  #endif
  static let dataKey = "authCreds"
  static let serverPassword = "serverPassword"
}

enum TranscodingSettings {
  static let availableBitRate = [
    "0", "32", "48", "64", "80", "96", "112", "128", "160", "192", "224", "256", "320",
  ]
  static let sourceBitRate = "0"
  static let sourceFormat = "raw"
  static let targetFormat = "mp3"
}

enum PlayerBackground {
  static let availablePlayerBackground = ["solid", "translucent"]
  static let solid = "solid"
  static let translucent = "translucent"
}

enum LRCLIBSource {
  static func displayName(for urlString: String) -> String? {
    guard !urlString.isEmpty else { return nil }
    switch urlString {
    case "https://lrclib.net":
      return "lrclib.net"
    case "https://lrclib.flooo.club":
      return "lrclib.flooo.club"
    default:
      return "Custom"
    }
  }
}

// MARK: - Pad-aware bottom padding helper (pad/mac floating player is ~68pt tall)
// Returns 140 when now-playing on pad/mac (iPadOS 18+ / macCatalyst 18+), otherwise iPhone values unchanged.
var isPadOrMacLayout: Bool {
  #if targetEnvironment(macCatalyst)
    if #available(iOS 18.0, *) { return true }
    return false
  #else
    guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
    if #available(iOS 18.0, *) { return true }
    return false
  #endif
}

func playerContentBottomPadding(hasNowPlaying: Bool, iPhoneActive: CGFloat, iPhoneInactive: CGFloat) -> CGFloat {
  if hasNowPlaying {
    return isPadOrMacLayout ? 140 : iPhoneActive
  } else {
    return iPhoneInactive
  }
}

func playerContentBottomPadding(viewModel: PlayerViewModel, iPhoneActive: CGFloat, iPhoneInactive: CGFloat) -> CGFloat {
  let hasNow = viewModel.hasNowPlaying() && !viewModel.shouldHidePlayer
  return playerContentBottomPadding(hasNowPlaying: hasNow, iPhoneActive: iPhoneActive, iPhoneInactive: iPhoneInactive)
}

// MARK: - Isolated player presence (prevents progress storms)
// Observes only queue + shouldHidePlayer so parent views don't rebuild on every 1s progress tick.
final class PlayerPresenceObserver: ObservableObject {
  @Published var hasNowPlaying: Bool = PlayerViewModel.shared.hasNowPlaying() && !PlayerViewModel.shared.shouldHidePlayer
  private var cancellables = Set<AnyCancellable>()
  init() {
    Publishers.CombineLatest(PlayerViewModel.shared.$queue, PlayerViewModel.shared.$shouldHidePlayer)
      .map { queue, hide in !queue.isEmpty && !hide }
      .removeDuplicates()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] has in self?.hasNowPlaying = has }
      .store(in: &cancellables)
  }
}

struct PlayerBottomPadding: ViewModifier {
  @StateObject private var presence = PlayerPresenceObserver()
  var active: CGFloat
  var inactive: CGFloat
  func body(content: Content) -> some View {
    content.padding(.bottom, playerContentBottomPadding(hasNowPlaying: presence.hasNowPlaying, iPhoneActive: active, iPhoneInactive: inactive))
  }
}

/// Isolated track-identity observer: emits ONLY when the active track ID or
/// play/pause state actually changes (immune to 1s timer & scrub churn).
final class NowPlayingTrackObserver: ObservableObject {
  @Published var currentSongId: String = PlayerViewModel.shared.nowPlaying.id ?? ""
  @Published var isPlaying: Bool = PlayerViewModel.shared.isPlaying

  private var cancellables = Set<AnyCancellable>()

  init() {
    Publishers.CombineLatest(
      PlayerViewModel.shared.$queue,
      PlayerViewModel.shared.$activeQueueIdx
    )
    .map { queue, idx in
      queue.indices.contains(idx) ? (queue[idx].id ?? "") : ""
    }
    .removeDuplicates()
    .receive(on: DispatchQueue.main)
    .sink { [weak self] id in
      self?.currentSongId = id
    }
    .store(in: &cancellables)

    PlayerViewModel.shared.$isPlaying
      .removeDuplicates()
      .receive(on: DispatchQueue.main)
      .sink { [weak self] playing in
        self?.isPlaying = playing
      }
      .store(in: &cancellables)
  }
}

extension View {
  func playerBottomPadding(active: CGFloat, inactive: CGFloat) -> some View {
    modifier(PlayerBottomPadding(active: active, inactive: inactive))
  }

  /// Native popup-button menu on Catalyst, where SwiftUI popover menus can
  /// size to gigantic proportions. No-op on other platforms.
  @ViewBuilder
  func catalystNativeMenuStyle() -> some View {
    #if targetEnvironment(macCatalyst)
      self.menuStyle(.button)
    #else
      self
    #endif
  }
}

/// Search field: Catalyst hosts a custom field in the window toolbar (title
/// area) with fully controllable padding; other platforms use the native
/// navigation-bar drawer. Exactly one renders per platform, so call sites
/// use this alone (no separate `.searchable`).
extension View {
  @ViewBuilder
  func catalystAwareSearch(text: Binding<String>, prompt: String) -> some View {
    #if targetEnvironment(macCatalyst)
      self.toolbar {
        if #available(iOS 26.0, macOS 26.0, macCatalyst 26.0, *) {
          // macOS 26+ draws one shared capsule behind adjacent toolbar items,
          // which visually fuses the search field with the filter menu next
          // to it. Opt out so the field's own rounded background reads as a
          // separate control (and the filter keeps its own capsule).
          ToolbarItem(placement: .primaryAction) {
            CatalystToolbarSearchField(text: text, prompt: prompt)
          }
          .sharedBackgroundVisibility(.hidden)
        } else {
          ToolbarItem(placement: .primaryAction) {
            CatalystToolbarSearchField(text: text, prompt: prompt)
          }
        }
      }
    #else
      self.searchable(
        text: text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
    #endif
  }
}

#if targetEnvironment(macCatalyst)
  /// Custom toolbar search field shared by every Catalyst screen.
  private struct CatalystToolbarSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .foregroundColor(.secondary)
        TextField(prompt, text: $text)
          .textFieldStyle(.plain)
        if !text.isEmpty {
          Button {
            text = ""
          } label: {
            Image(systemName: "xmark.circle.fill")
              .foregroundColor(.secondary)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 8)
      .padding(.vertical, 5)
      .frame(width: 200)
      .background(
        .ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
      .padding(.top, 2)
    }
  }
#endif

/// Inline search field for iOS screens where the navigation-bar search
/// drawer is unavailable. Same look as the native drawer field; call sites
/// render it above their content on iOS only (Catalyst uses the toolbar
/// field via `catalystAwareSearch`).
struct InlineSearchField: View {
  @Binding var text: String
  var prompt = "Search"

  var body: some View {
    HStack(spacing: 6) {
      Image(systemName: "magnifyingglass")
        .foregroundColor(.secondary)
      TextField(prompt, text: $text)
        .textFieldStyle(.plain)
      if !text.isEmpty {
        Button {
          text = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
            .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 7)
    .background(Color(.secondarySystemBackground))
    .cornerRadius(10)
  }
}
#if targetEnvironment(macCatalyst)
  /// Plain navigation-bar heading: system font and primary label color, no
  /// toolbar shared background (macOS 26 Liquid Glass). Deliberately not
  /// `customFont` — that forces the app's purple accent color, which reads as
  /// a tappable control instead of a window title.
  private struct CatalystNavigationHeading: View {
    let title: String

    var body: some View {
      Text(title)
        .font(.headline)
        .foregroundStyle(.primary)
        .lineLimit(1)
        .fixedSize()
    }
  }
#endif

#if targetEnvironment(macCatalyst)
  /// Invisible anchor attached to each screen. When SwiftUI inserts it into the
  /// window, the enclosing navigation stack already exists — lifting it right
  /// away means a freshly built page is never painted in the unlifted position
  /// (which reads as the header jumping after a tab switch).
  final class CatalystHeaderLiftAnchorView: UIView {
    var onWindow: (() -> Void)?

    override func willMove(toWindow newWindow: UIWindow?) {
      super.willMove(toWindow: newWindow)
      // Fires *before* the subtree is attached and laid out, so the lift is in
      // place before the navigation controller places its bar.
      if newWindow != nil { onWindow?() }
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      if window != nil { onWindow?() }
    }
  }

  struct CatalystHeaderLiftAnchor: UIViewRepresentable {
    func makeUIView(context: Context) -> CatalystHeaderLiftAnchorView {
      let view = CatalystHeaderLiftAnchorView(frame: .zero)
      view.isUserInteractionEnabled = false
      view.backgroundColor = .clear
      view.onWindow = { [weak view] in
        guard let view = view else { return }
        // Walk up to the enclosing navigation controller's root view (its
        // `next` responder is the controller) and lift its host before this
        // page is painted. The window's safe area can still be zero at this
        // point, so the lift reads the safe area itself on every layout pass.
        var candidate: UIView? = view
        while let ancestor = candidate {
          if let nav = ancestor.next as? UINavigationController {
            SceneDelegate.wrapCatalystHeader(
              for: nav.view, topInset: nav.view.window?.safeAreaInsets.top ?? 0)
            return
          }
          candidate = ancestor.superview
        }
      }
      return view
    }

    func updateUIView(_ uiView: CatalystHeaderLiftAnchorView, context: Context) {}
  }
#endif

/// Page heading.
///
/// On Catalyst the window titlebar carries no title (see SceneDelegate:
/// `titleVisibility = .hidden`) and the heading is hosted in the navigation
/// bar, on the same row as the toolbar actions instead of on a title row of
/// its own. It sits at the leading edge of the content area (right of the
/// sidebar), the usual macOS sidebar-app placement. iOS keeps its heading.
///
/// - Note: Top-level `extension View` lives in this file; the `#if` keeps
///   both branches' opaque `some View` types consistent per platform.
extension View {
  @ViewBuilder
  func catalystAwareNavigationTitle(
    _ title: String,
    displayMode: NavigationBarItem.TitleDisplayMode = .automatic
  ) -> some View {
    #if targetEnvironment(macCatalyst)
      self.toolbar {
        if #available(iOS 26.0, macOS 26.0, macCatalyst 26.0, *) {
          ToolbarItem(placement: .navigation) {
            CatalystNavigationHeading(title: title)
          }
          .sharedBackgroundVisibility(.hidden)
        } else {
          ToolbarItem(placement: .navigation) {
            CatalystNavigationHeading(title: title)
          }
        }
      }
      .background(CatalystHeaderLiftAnchor())
    #else
      // Note: `navigationTitle(_:displayMode:)` does not exist — the older
      // `navigationBarTitle` spelling with `.automatic` renders identically.
      self.navigationBarTitle(title, displayMode: displayMode)
    #endif
  }
}


// MARK: - Orfeo Pro 120FPS Artwork Pipeline, Haptics, Toast & Swipe Engine

enum OrfeoImagePipelineConfigurator {
  private static var didConfigure = false

  static func configure() {
    guard !didConfigure else { return }
    didConfigure = true

    ImageCache.shared.costLimit = 160 * 1024 * 1024
    ImageCache.shared.countLimit = 900

    var config = ImagePipeline.Configuration()
    if let dataCache = try? DataCache(name: "cl.abraham.orfeo.artwork") {
      dataCache.sizeLimit = 320 * 1024 * 1024
      config.dataCache = dataCache
    }
    config.isDecompressionEnabled = true
    ImagePipeline.shared = ImagePipeline(configuration: config)
  }

  /// Strips volatile Subsonic auth query parameters (`t`, `s`, `u`, `v`, `c`, `f`)
  /// so cached cover art survives login token salt refreshes and offline launches.
  static func canonicalImageId(for rawPathOrUrl: String, pixelMax: Int) -> String {
    guard !rawPathOrUrl.isEmpty else { return "" }
    if rawPathOrUrl.hasPrefix("/") {
      return "file://\(rawPathOrUrl)#px=\(pixelMax)"
    }
    if rawPathOrUrl.contains("/rest/getCoverArt"),
      let comps = URLComponents(string: rawPathOrUrl),
      let items = comps.queryItems,
      let artId = items.first(where: { $0.name == "id" })?.value,
      !artId.isEmpty
    {
      return "orfeo-cover://\(artId)#px=\(pixelMax)"
    }
    return "\(rawPathOrUrl)#px=\(pixelMax)"
  }

  static func makeRequest(pathOrUrl: String, pointSize: CGFloat, highPriority: Bool = false) -> ImageRequest? {
    let trimmed = pathOrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }

    let resolvedURL: URL?
    if trimmed.hasPrefix("/") {
      resolvedURL = URL(fileURLWithPath: trimmed)
    } else {
      resolvedURL = URL(string: trimmed)
    }
    guard let url = resolvedURL else { return nil }

    let scale: CGFloat = 3.0
    let clampedPoints = max(24, min(pointSize, 512))
    let rawPixels = clampedPoints * scale
    // Bucket pixel sizes into standard tiers so Home, Albums, Search & Miniplayer share decoded Nuke cache entries
    let bucketedPixels: Float
    if rawPixels <= 180 {
      bucketedPixels = 180
    } else if rawPixels <= 420 {
      bucketedPixels = 420
    } else if rawPixels <= 600 {
      bucketedPixels = 600
    } else {
      bucketedPixels = 1024
    }
    let key = canonicalImageId(for: trimmed, pixelMax: Int(bucketedPixels))
    let thumb = ImageRequest.ThumbnailOptions(maxPixelSize: bucketedPixels)

    return ImageRequest(
      url: url,
      priority: highPriority ? .high : .normal,
      userInfo: [
        .imageIdKey: key,
        .thumbnailKey: thumb,
      ]
    )
  }
}

/// Unified off-main-thread cached artwork view for both local downloaded covers
/// and remote Navidrome/Subsonic covers. Replaces synchronous `UIImage(contentsOfFile:)`.
struct OrfeoArtworkView: View, Equatable {
  let pathOrUrl: String
  let size: CGFloat
  var cornerRadius: CGFloat = 8
  var contentMode: ContentMode = .fill
  var placeholderIcon: String = "music.note"
  var highPriority: Bool = false

  static func == (lhs: OrfeoArtworkView, rhs: OrfeoArtworkView) -> Bool {
    lhs.pathOrUrl == rhs.pathOrUrl
      && lhs.size == rhs.size
      && lhs.cornerRadius == rhs.cornerRadius
      && lhs.placeholderIcon == rhs.placeholderIcon
  }

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
    if let request = OrfeoImagePipelineConfigurator.makeRequest(
      pathOrUrl: pathOrUrl, pointSize: size, highPriority: highPriority
    ) {
      LazyImage(request: request) { state in
        if let image = state.image {
          image
            .resizable()
            .aspectRatio(contentMode: contentMode)
        } else {
          ZStack {
            Color.white.opacity(0.06)
            Image(systemName: placeholderIcon)
              .font(.system(size: max(13, size * 0.34), weight: .medium))
              .foregroundColor(Color(red: 0.898, green: 0.765, blue: 0.482).opacity(0.65))
          }
        }
      }
      .frame(width: size, height: size)
      .clipShape(shape)
    } else {
      ZStack {
        Color.white.opacity(0.06)
        Image(systemName: placeholderIcon)
          .font(.system(size: max(13, size * 0.34), weight: .medium))
          .foregroundColor(Color(red: 0.898, green: 0.765, blue: 0.482).opacity(0.65))
      }
      .frame(width: size, height: size)
      .clipShape(shape)
    }
  }
}

struct AmbientPalette: Equatable {
  let primary: Color
  let secondary: Color

  static let fallback = AmbientPalette(
    primary: Color(red: 0.16, green: 0.13, blue: 0.09),
    secondary: Color(red: 0.04, green: 0.04, blue: 0.055)
  )
}

private final class AmbientPaletteBox: NSObject {
  let palette: AmbientPalette
  init(_ palette: AmbientPalette) { self.palette = palette }
}

final class ArtworkColorExtractor {
  static let shared = ArtworkColorExtractor()
  private let cache = NSCache<NSString, AmbientPaletteBox>()

  private init() {
    cache.countLimit = 240
  }

  func extractPalette(for pathOrUrl: String, completion: @escaping (AmbientPalette) -> Void) {
    let key = OrfeoImagePipelineConfigurator.canonicalImageId(for: pathOrUrl, pixelMax: 64)
    guard !key.isEmpty else {
      completion(.fallback)
      return
    }
    if let hit = cache.object(forKey: key as NSString) {
      completion(hit.palette)
      return
    }
    guard let request = OrfeoImagePipelineConfigurator.makeRequest(
      pathOrUrl: pathOrUrl, pointSize: 40, highPriority: false
    ) else {
      completion(.fallback)
      return
    }

    Task.detached(priority: .utility) {
      guard let uiImage = try? await ImagePipeline.shared.image(for: request),
        let cgImage = uiImage.cgImage
      else {
        await MainActor.run { completion(.fallback) }
        return
      }

      let palette = Self.sampleColors(from: cgImage)
      self.cache.setObject(AmbientPaletteBox(palette), forKey: key as NSString)
      await MainActor.run { completion(palette) }
    }
  }

  private static func sampleColors(from cgImage: CGImage) -> AmbientPalette {
    let width = 12
    let height = 12
    var raw = [UInt8](repeating: 0, count: width * height * 4)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
      data: &raw,
      width: width,
      height: height,
      bitsPerComponent: 8,
      bytesPerRow: width * 4,
      space: colorSpace,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else {
      return .fallback
    }
    ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

    var rSumTop: Double = 0, gSumTop: Double = 0, bSumTop: Double = 0, wTop: Double = 0
    var rSumBot: Double = 0, gSumBot: Double = 0, bSumBot: Double = 0, wBot: Double = 0

    for y in 0..<height {
      for x in 0..<width {
        let idx = (y * width + x) * 4
        let r = Double(raw[idx]) / 255.0
        let g = Double(raw[idx + 1]) / 255.0
        let b = Double(raw[idx + 2]) / 255.0
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let sat = maxC > 0 ? (maxC - minC) / maxC : 0
        // Weight vibrant mid-tone pixels higher than pure black/white
        let weight = 0.25 + sat * 1.6

        if y < height / 2 {
          rSumTop += r * weight
          gSumTop += g * weight
          bSumTop += b * weight
          wTop += weight
        } else {
          rSumBot += r * weight
          gSumBot += g * weight
          bSumBot += b * weight
          wBot += weight
        }
      }
    }

    func clampDark(_ r: Double, _ g: Double, _ b: Double, maxLum: Double, boost: Double) -> Color {
      var cr = r * boost
      var cg = g * boost
      var cb = b * boost
      let lum = 0.2126 * cr + 0.7152 * cg + 0.0722 * cb
      if lum > maxLum, lum > 0.001 {
        let ratio = maxLum / lum
        cr *= ratio
        cg *= ratio
        cb *= ratio
      }
      return Color(
        red: min(max(cr, 0.03), 0.65),
        green: min(max(cg, 0.03), 0.65),
        blue: min(max(cb, 0.04), 0.68)
      )
    }

    let r1 = wTop > 0 ? rSumTop / wTop : 0.16
    let g1 = wTop > 0 ? gSumTop / wTop : 0.13
    let b1 = wTop > 0 ? bSumTop / wTop : 0.09

    let r2 = wBot > 0 ? rSumBot / wBot : 0.05
    let g2 = wBot > 0 ? gSumBot / wBot : 0.05
    let b2 = wBot > 0 ? bSumBot / wBot : 0.07

    return AmbientPalette(
      primary: clampDark(r1, g1, b1, maxLum: 0.34, boost: 0.92),
      secondary: clampDark(r2, g2, b2, maxLum: 0.14, boost: 0.55)
    )
  }
}

enum OrfeoHaptics {
  #if os(iOS) && !targetEnvironment(macCatalyst)
    private static let lightGen = UIImpactFeedbackGenerator(style: .light)
    private static let mediumGen = UIImpactFeedbackGenerator(style: .medium)
    private static let selectionGen = UISelectionFeedbackGenerator()
    private static let notifyGen = UINotificationFeedbackGenerator()
  #endif

  static func prepare() {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      lightGen.prepare()
      selectionGen.prepare()
    #endif
  }

  static func light() {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      lightGen.impactOccurred()
    #endif
  }

  static func medium() {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      mediumGen.impactOccurred()
    #endif
  }

  static func selection() {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      selectionGen.selectionChanged()
    #endif
  }

  static func success() {
    #if os(iOS) && !targetEnvironment(macCatalyst)
      notifyGen.notificationOccurred(.success)
    #endif
  }
}

struct OrfeoToastMessage: Equatable, Identifiable {
  let id = UUID()
  let title: String
  let systemImage: String
}

final class OrfeoToastCenter: ObservableObject {
  static let shared = OrfeoToastCenter()
  @Published var current: OrfeoToastMessage?
  private var dismissTask: Task<Void, Never>?

  private init() {}

  func show(_ title: String, icon: String = "checkmark.circle.fill") {
    let msg = OrfeoToastMessage(title: title, systemImage: icon)
    dismissTask?.cancel()
    DispatchQueue.main.async {
      withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
        self.current = msg
      }
    }
    dismissTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 1_900_000_000)
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.22)) {
        if self.current?.id == msg.id {
          self.current = nil
        }
      }
    }
  }
}

struct OrfeoToastOverlay: View {
  @ObservedObject private var center = OrfeoToastCenter.shared
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"

  var body: some View {
    if let toast = center.current {
      let accent = OrfeoTheme.accentColor(for: accentPreset)
      HStack(spacing: 8) {
        Image(systemName: toast.systemImage)
          .font(.system(size: 14, weight: .semibold))
          .foregroundColor(accent)
        Text(toast.title)
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
          .lineLimit(1)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 10)
      .background(Color(red: 0.09, green: 0.085, blue: 0.105).opacity(0.96))
      .clipShape(Capsule())
      .overlay(Capsule().stroke(accent.opacity(0.38), lineWidth: 0.9))
      .shadow(color: .black.opacity(0.5), radius: 12, x: 0, y: 5)
      .transition(.move(edge: .bottom).combined(with: .opacity))
      .allowsHitTesting(false)
    }
  }
}

/// Spotify-style horizontal row swipe modifier that coexists smoothly with
/// vertical `ScrollView` + `LazyVStack` scrolling:
/// - Swipe Right: Add to Queue (`text.badge.plus`) with haptic + toast
/// - Swipe Left: Favorite (`heart.fill`) toggle with haptic + toast
struct SpotifySwipeRow: ViewModifier {
  var onQueue: () -> Void
  var onSecondary: (() -> Void)? = nil
  var secondaryIcon: String = "heart.fill"

  @GestureState private var dragOffsetX: CGFloat = 0
  @State private var crossedThreshold: Bool = false

  private let triggerThreshold: CGFloat = 62

  private var offsetX: CGFloat { dragOffsetX }

  func body(content: Content) -> some View {
    ZStack {
      if offsetX != 0 {
        HStack {
          if offsetX > 0 {
            HStack(spacing: 6) {
              Image(systemName: "text.badge.plus")
                .font(.system(size: 15, weight: .bold))
              if offsetX >= triggerThreshold {
                Text("En cola")
                  .font(.system(size: 11, weight: .bold))
              }
            }
            .foregroundColor(.black)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(
              Capsule().fill(
                offsetX >= triggerThreshold
                  ? Color(red: 0.25, green: 0.82, blue: 0.54)
                  : Color(red: 0.898, green: 0.765, blue: 0.482).opacity(0.85)
              )
            )
            .scaleEffect(offsetX >= triggerThreshold ? 1.05 : 0.92)
            .padding(.leading, 16)
          }
          Spacer()
          if offsetX < 0, onSecondary != nil {
            Image(systemName: secondaryIcon)
              .font(.system(size: 15, weight: .bold))
              .foregroundColor(.white)
              .padding(9)
              .background(
                Circle().fill(
                  abs(offsetX) >= triggerThreshold
                    ? Color(red: 0.89, green: 0.31, blue: 0.35)
                    : Color.white.opacity(0.2)
                )
              )
              .scaleEffect(abs(offsetX) >= triggerThreshold ? 1.08 : 0.92)
              .padding(.trailing, 16)
          }
        }
      }

      content
        .offset(x: offsetX)
        .animation(.spring(response: 0.28, dampingFraction: 0.8), value: offsetX == 0)
        .simultaneousGesture(
          DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .updating($dragOffsetX) { value, state, _ in
              let dx = value.translation.width
              let dy = value.translation.height
              // Strict horizontal lock: ignore vertical scrolls so rows never jiggle or get stuck
              guard abs(dx) > abs(dy) * 1.8 else {
                state = 0
                return
              }
              if dx < 0 && onSecondary == nil {
                state = 0
                return
              }
              let damped = dx > 0 ? min(dx * 0.78, 96) : max(dx * 0.78, -96)
              state = damped
              let nowCrossed = abs(damped) >= triggerThreshold
              if nowCrossed && !crossedThreshold {
                DispatchQueue.main.async {
                  crossedThreshold = true
                  OrfeoHaptics.medium()
                }
              } else if !nowCrossed && crossedThreshold {
                DispatchQueue.main.async { crossedThreshold = false }
              }
            }
            .onEnded { value in
              crossedThreshold = false
              let dx = value.translation.width
              let dy = value.translation.height
              guard abs(dx) > abs(dy) * 1.8 else { return }
              let damped = dx > 0 ? min(dx * 0.78, 96) : max(dx * 0.78, -96)
              if damped >= triggerThreshold {
                onQueue()
              } else if damped <= -triggerThreshold, let onSecondary {
                onSecondary()
              }
            }
        )
    }
  }
}

extension View {
  func spotifySwipeActions(
    onQueue: @escaping () -> Void,
    onSecondary: (() -> Void)? = nil,
    secondaryIcon: String = "heart.fill"
  ) -> some View {
    modifier(
      SpotifySwipeRow(
        onQueue: onQueue,
        onSecondary: onSecondary,
        secondaryIcon: secondaryIcon
      )
    )
  }
}

/// Compact per-track download indicator shared across SongsView, Album SongView,
/// PlaylistDetailView, and LikedSongsView.
struct TrackDownloadBadge: View {
  let isDownloaded: Bool
  let downloadItem: DownloadItem?
  let accent: Color

  var body: some View {
    if let item = downloadItem, item.status == .downloading || item.status == .queued || item.status == .idle {
      if item.status == .downloading {
        ZStack {
          Circle()
            .stroke(Color.white.opacity(0.18), lineWidth: 2)
          Circle()
            .trim(from: 0, to: CGFloat(min(max(item.progress / 100.0, 0.05), 1.0)))
            .stroke(accent, style: StrokeStyle(lineWidth: 2, lineCap: .round))
            .rotationEffect(.degrees(-90))
        }
        .frame(width: 14, height: 14)
      } else {
        Image(systemName: "arrow.down.circle.dotted")
          .font(.system(size: 13, weight: .semibold))
          .foregroundColor(accent.opacity(0.8))
      }
    } else if isDownloaded {
      Image(systemName: "arrow.down.circle.fill")
        .font(.system(size: 13))
        .foregroundColor(accent)
    }
  }
}

// MARK: - Apple Music / Spotify Style Reusable Components

/// Smooth marquee text that only scrolls when the text overflows its container width.
struct OrfeoMarqueeText: View {
  let text: String
  let font: Font
  let color: Color
  var speed: Double = 28.0
  var delay: Double = 1.6

  @State private var textWidth: CGFloat = 0
  @State private var containerWidth: CGFloat = 0
  @State private var offset: CGFloat = 0
  @State private var animationId = UUID()

  private var needsScroll: Bool { textWidth > containerWidth + 2 }
  private let gap: CGFloat = 36

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        if needsScroll {
          HStack(spacing: gap) {
            label
            label
          }
          .offset(x: offset)
        } else {
          label
        }
      }
      .frame(width: geo.size.width, alignment: .leading)
      .clipped()
      .mask(
        HStack(spacing: 0) {
          if needsScroll && offset < -1 {
            LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
              .frame(width: 10)
          }
          Rectangle().fill(Color.black)
          if needsScroll {
            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
              .frame(width: 14)
          }
        }
      )
      .onAppear {
        containerWidth = geo.size.width
        restartMarquee()
      }
      .onChange(of: geo.size.width) { newW in
        containerWidth = newW
        restartMarquee()
      }
      .onChange(of: text) { _ in
        restartMarquee()
      }
    }
    .background(
      label
        .fixedSize(horizontal: true, vertical: false)
        .hidden()
        .background(
          GeometryReader { tGeo in
            Color.clear
              .onAppear {
                textWidth = tGeo.size.width
                restartMarquee()
              }
              .onChange(of: tGeo.size.width) { newW in
                textWidth = newW
                restartMarquee()
              }
          }
        )
    )
    .id(animationId)
  }

  private var label: some View {
    Text(text)
      .font(font)
      .foregroundColor(color)
      .lineLimit(1)
      .fixedSize(horizontal: true, vertical: false)
  }

  private func restartMarquee() {
    offset = 0
    guard needsScroll else { return }
    let distance = textWidth + gap
    let duration = max(3.0, Double(distance) / speed)
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      guard needsScroll else { return }
      withAnimation(.linear(duration: duration).repeatForever(autoreverses: false)) {
        offset = -distance
      }
    }
  }
}

/// Subtle pulsing skeleton shimmer for loading lists & album grids.
struct OrfeoSkeletonModifier: ViewModifier {
  @State private var pulse = false
  func body(content: Content) -> some View {
    content
      .opacity(pulse ? 0.42 : 0.16)
      .onAppear {
        withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
          pulse = true
        }
      }
  }
}

struct OrfeoSkeletonRow: View {
  var body: some View {
    HStack(spacing: 12) {
      RoundedRectangle(cornerRadius: 8, style: .continuous)
        .fill(Color.white)
        .frame(width: 48, height: 48)
      VStack(alignment: .leading, spacing: 7) {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
          .fill(Color.white)
          .frame(width: 170, height: 13)
        RoundedRectangle(cornerRadius: 4, style: .continuous)
          .fill(Color.white)
          .frame(width: 110, height: 10)
      }
      Spacer()
    }
    .padding(.vertical, 6)
    .modifier(OrfeoSkeletonModifier())
  }
}

struct OrfeoSkeletonCard: View {
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(Color.white)
        .aspectRatio(1, contentMode: .fit)
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(Color.white)
        .frame(height: 12)
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(Color.white)
        .frame(width: 80, height: 10)
    }
    .modifier(OrfeoSkeletonModifier())
  }
}

/// Clean Apple Music / Spotify-style empty state view.
struct OrfeoEmptyStateView: View {
  let icon: String
  let title: String
  let subtitle: String
  var actionTitle: String? = nil
  var action: (() -> Void)? = nil

  var body: some View {
    VStack(spacing: 12) {
      Image(systemName: icon)
        .font(.system(size: 38, weight: .light))
        .foregroundColor(OrfeoTheme.gold.opacity(0.75))
      Text(title)
        .font(.system(size: 17, weight: .semibold))
        .foregroundColor(.white.opacity(0.92))
        .multilineTextAlignment(.center)
      Text(subtitle)
        .font(.system(size: 13))
        .foregroundColor(.white.opacity(0.55))
        .multilineTextAlignment(.center)
        .padding(.horizontal, 28)
      if let actionTitle, let action {
        Button(action: action) {
          Text(actionTitle)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(.black)
            .padding(.horizontal, 18)
            .padding(.vertical, 9)
            .background(Capsule().fill(OrfeoTheme.gold))
        }
        .padding(.top, 4)
      }
    }
    .frame(maxWidth: .infinity)
    .padding(.vertical, 48)
  }
}

/// Honest favorite toggle helper with offline check, star/unstar toggle, and accurate toast feedback.
enum OrfeoFavoriteHelper {
  static func toggleFavorite(
    songId: String,
    title: String,
    currentlyStarred: Bool,
    onCompleted: ((Bool) -> Void)? = nil
  ) {
    guard NetworkMonitor.shared.isServerReachable else {
      OrfeoHaptics.light()
      OrfeoToastCenter.shared.show("Sin conexión con Odiseo", icon: "wifi.slash")
      return
    }
    if currentlyStarred {
      AlbumService.shared.unstarSong(id: songId) { ok in
        DispatchQueue.main.async {
          if ok {
            OrfeoHaptics.light()
            OrfeoToastCenter.shared.show("Quitada de favoritas: \(title)", icon: "heart.slash")
            onCompleted?(false)
          } else {
            OrfeoToastCenter.shared.show("No se pudo actualizar favorita", icon: "exclamationmark.triangle")
          }
        }
      }
    } else {
      AlbumService.shared.starSong(id: songId) { ok in
        DispatchQueue.main.async {
          if ok {
            OrfeoHaptics.medium()
            OrfeoToastCenter.shared.show("Favorita: \(title)", icon: "heart.fill")
            onCompleted?(true)
          } else {
            OrfeoToastCenter.shared.show("No se pudo guardar favorita", icon: "exclamationmark.triangle")
          }
        }
      }
    }
  }
}
