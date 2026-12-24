//
//  UserDefaultsManager.swift
//  flo
//
//  Created by rizaldy on 09/06/24.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

extension Notification.Name {
  static let crossfadeSettingDidChange = Notification.Name("flo.crossfadeSettingDidChange")
}

class UserDefaultsManager {
  static func getAll() -> [String: Any] {
    var result = [String: Any]()

    // filter only the "important" part because the rest is displayed via the UI
    let keys = [
      UserDefaultsKeys.serverURL,
      UserDefaultsKeys.nowPlayingProgress,
      UserDefaultsKeys.queueActiveIdx,
      UserDefaultsKeys.playbackMode,
      UserDefaultsKeys.isShuffling,
    ]

    for key in keys {
      if let value = UserDefaults.standard.object(forKey: key) {
        result[key] = value
      }
    }

    return result
  }

  static func removeObject(key: String) {
    UserDefaults.standard.removeObject(forKey: key)
  }

  static var travelModeEnabled: Bool {
    get { UserDefaults.standard.bool(forKey: "orfeo_travel_mode_enabled") }
    set { UserDefaults.standard.set(newValue, forKey: "orfeo_travel_mode_enabled") }
  }

  static var travelModeMaxGB: Double {
    get {
      let val = UserDefaults.standard.double(forKey: "orfeo_travel_mode_max_gb")
      return val > 0 ? val : 4.0
    }
    set { UserDefaults.standard.set(max(1.0, min(20.0, newValue)), forKey: "orfeo_travel_mode_max_gb") }
  }

  static var serverBaseURL: String {
    get {
      return UserDefaults.standard.string(forKey: UserDefaultsKeys.serverURL) ?? ""
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.serverURL)
    }
  }

  static var queueActiveIdx: Int {
    get {
      return UserDefaults.standard.integer(forKey: UserDefaultsKeys.queueActiveIdx)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.queueActiveIdx)
    }
  }

  static var nowPlayingProgress: Double {
    get {
      return UserDefaults.standard.double(forKey: UserDefaultsKeys.nowPlayingProgress)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.nowPlayingProgress)
    }
  }

  static var isShuffling: Bool {
    get {
      return UserDefaults.standard.bool(forKey: UserDefaultsKeys.isShuffling)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.isShuffling)
    }
  }

  static var playbackMode: String {
    get {
      return UserDefaults.standard.string(forKey: UserDefaultsKeys.playbackMode)
        ?? PlaybackMode.defaultPlayback
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.playbackMode)
    }
  }

  static var enableDebug: Bool {
    get {
      return UserDefaults.standard.bool(forKey: UserDefaultsKeys.enableDebug)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.enableDebug)
    }
  }

  static var maxBitRate: String {
    get {
      return UserDefaults.standard.string(forKey: UserDefaultsKeys.enableMaxBitRate)
        ?? TranscodingSettings.sourceBitRate
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.enableMaxBitRate)
    }
  }

  static var playerBackground: String {
    get {
      return PlayerBackground.translucent
    }
    set {
      UserDefaults.standard.set(
        PlayerBackground.translucent, forKey: UserDefaultsKeys.playerBackground)
    }
  }

  static var saveLoginInfo: Bool {
    get {
      return UserDefaults.standard.bool(forKey: UserDefaultsKeys.saveLoginInfo)
    }

    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.saveLoginInfo)
    }
  }

  static var LRCLIBServerURL: String {
    get {
      let val = UserDefaults.standard.string(forKey: UserDefaultsKeys.LRCLIBServerURL)
      return (val == nil || val!.isEmpty) ? "https://lrclib.net" : val!
    }

    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.LRCLIBServerURL)
    }
  }

  static var streamCacheMaxSize: Int64 {
    get {
      let stored = UserDefaults.standard.object(forKey: UserDefaultsKeys.streamCacheMaxSize)
      return (stored as? Int64) ?? (512 * 1024 * 1024)  // Orfeo: 512 MB activo por defecto para precarga instantánea
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.streamCacheMaxSize)
    }
  }

  /// Ordered list of pinned downloaded-album ids (legacy downloads-only format).
  /// Kept for one-time migration into `pinnedItems`.
  static var pinnedAlbumIds: [String] {
    get {
      return UserDefaults.standard.stringArray(forKey: UserDefaultsKeys.pinnedAlbums) ?? []
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.pinnedAlbums)
    }
  }

  /// Pinned library items (albums, artists, playlists) in pin order
  /// (most recently pinned first). Stored as JSON.
  static var pinnedItems: [PinnedItem] {
    get {
      guard let data = UserDefaults.standard.data(forKey: UserDefaultsKeys.pinnedItems),
        let items = try? JSONDecoder().decode([PinnedItem].self, from: data)
      else {
        return []
      }
      return items
    }
    set {
      let data = try? JSONEncoder().encode(newValue)
      UserDefaults.standard.set(data, forKey: UserDefaultsKeys.pinnedItems)
    }
  }

  static var libraryViewV2: Bool {
    get {
      return UserDefaults.standard.bool(forKey: UserDefaultsKeys.libraryViewV2)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.libraryViewV2)
    }
  }

  /// Crossfade duration in seconds. 0 (the default) means off; any positive
  /// value enables crossfade, which takes precedence over gapless playback.
  static var crossfadeDuration: Double {
    get {
      return UserDefaults.standard.double(forKey: UserDefaultsKeys.crossfadeDuration)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.crossfadeDuration)
      NotificationCenter.default.post(name: .crossfadeSettingDidChange, object: nil)
    }
  }

  /// Crossfade is on when a positive duration is set.
  static var crossfadeEnabled: Bool {
    return crossfadeDuration > 0
  }

  static var playbackVolume: Float {
    get {
      if UserDefaults.standard.object(forKey: UserDefaultsKeys.playbackVolume) == nil {
        return 1.0
      }
      return UserDefaults.standard.float(forKey: UserDefaultsKeys.playbackVolume)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.playbackVolume)
    }
  }

  static var equalizerPreset: String {
    get {
      return UserDefaults.standard.string(forKey: UserDefaultsKeys.equalizerPreset) ?? "off"
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.equalizerPreset)
    }
  }

  static var uiFontScale: Float {
    get {
      if UserDefaults.standard.object(forKey: UserDefaultsKeys.uiFontScale) == nil {
        return 1.0
      }
      let raw = UserDefaults.standard.float(forKey: UserDefaultsKeys.uiFontScale)
      // Clamp on read so out-of-bounds values persisted externally are normalized
      return min(max(raw, 0.8), 1.4)
    }
    set {
      let clamped = min(max(newValue, 0.8), 1.4)
      UserDefaults.standard.set(clamped, forKey: UserDefaultsKeys.uiFontScale)
    }
  }

  static var libraryV2Segment: String {
    get {
      return UserDefaults.standard.string(forKey: UserDefaultsKeys.libraryV2Segment) ?? "Library"
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.libraryV2Segment)
    }
  }

  /// Number of times the user has tipped a given product. Stored per product so
  /// it survives relaunch, and recoverable from StoreKit history on reinstall.
  static func tipCount(for productID: String) -> Int {
    return UserDefaults.standard.integer(forKey: "tipCount.\(productID)")
  }

  static func setTipCount(_ count: Int, for productID: String) {
    UserDefaults.standard.set(count, forKey: "tipCount.\(productID)")
  }

  static var orfeoBufferSeconds: Double {
    get {
      if UserDefaults.standard.object(forKey: UserDefaultsKeys.orfeoBufferSeconds) == nil {
        return 15.0
      }
      let v = UserDefaults.standard.double(forKey: UserDefaultsKeys.orfeoBufferSeconds)
      return min(max(v, 5.0), 30.0)
    }
    set {
      UserDefaults.standard.set(min(max(newValue, 5.0), 30.0), forKey: UserDefaultsKeys.orfeoBufferSeconds)
    }
  }

}

extension UserDefaultsKeys {
  static let libraryV2Segment = "libraryV2Segment"
  static let orfeoAccentPreset = "orfeoAccentPreset"
  static let orfeoBackgroundStyle = "orfeoBackgroundStyle"
  static let orfeoForceDarkMode = "orfeoForceDarkMode"
  static let orfeoMiniPlayerNextBtn = "orfeoMiniPlayerNextBtn"
  static let orfeoMiniPlayerProgress = "orfeoMiniPlayerProgress"
  static let orfeoShowLaunchSplash = "orfeoShowLaunchSplash"
  static let orfeoAutoplayEnabled = "orfeoAutoplayEnabled"
  static let orfeoPlayHistoryV1 = "orfeoPlayHistoryV1"
  static let orfeoBufferSeconds = "orfeoBufferSeconds"
}

struct OrfeoThemePreset: Identifiable {
  let id: String
  let name: String
  let subtitle: String
  let backgroundStyle: String
  let accentPreset: String
  let previewBg: Color
  let previewSurface: Color
  let previewAccent: Color
  let previewSecondary: Color
}

enum OrfeoTheme {
  static let gold = Color(red: 0.898, green: 0.765, blue: 0.482)

  /// Complete curated themes (1 tap sets both background & matching accent).
  static let curatedPresets: [OrfeoThemePreset] = [
    OrfeoThemePreset(
      id: "dracula",
      name: "Dracula",
      subtitle: "Clásico vampírico",
      backgroundStyle: "dracula",
      accentPreset: "draculaPurple",
      previewBg: Color(red: 0.157, green: 0.165, blue: 0.212),
      previewSurface: Color(red: 0.220, green: 0.231, blue: 0.298),
      previewAccent: Color(red: 0.741, green: 0.576, blue: 0.976),
      previewSecondary: Color(red: 1.0, green: 0.475, blue: 0.776)
    ),
    OrfeoThemePreset(
      id: "cyberpunk",
      name: "Cyberpunk",
      subtitle: "Neón rosa & cian",
      backgroundStyle: "cyberpunk",
      accentPreset: "cyberCyan",
      previewBg: Color(red: 0.055, green: 0.075, blue: 0.135),
      previewSurface: Color(red: 0.095, green: 0.125, blue: 0.215),
      previewAccent: Color(red: 0.243, green: 0.784, blue: 0.910),
      previewSecondary: Color(red: 1.0, green: 0.345, blue: 0.651)
    ),
    OrfeoThemePreset(
      id: "tokyoNight",
      name: "Tokyo Night",
      subtitle: "Azul nocturno",
      backgroundStyle: "tokyoNight",
      accentPreset: "tokyoBlue",
      previewBg: Color(red: 0.102, green: 0.106, blue: 0.149),
      previewSurface: Color(red: 0.141, green: 0.157, blue: 0.231),
      previewAccent: Color(red: 0.478, green: 0.635, blue: 0.969),
      previewSecondary: Color(red: 0.733, green: 0.604, blue: 0.969)
    ),
    OrfeoThemePreset(
      id: "catppuccin",
      name: "Catppuccin",
      subtitle: "Mocha pastel",
      backgroundStyle: "catppuccin",
      accentPreset: "mochaMauve",
      previewBg: Color(red: 0.118, green: 0.118, blue: 0.180),
      previewSurface: Color(red: 0.180, green: 0.184, blue: 0.267),
      previewAccent: Color(red: 0.796, green: 0.651, blue: 0.969),
      previewSecondary: Color(red: 0.961, green: 0.761, blue: 0.906)
    ),
    OrfeoThemePreset(
      id: "nord",
      name: "Nord Aurora",
      subtitle: "Ártico limpio",
      backgroundStyle: "nord",
      accentPreset: "nordFrost",
      previewBg: Color(red: 0.180, green: 0.204, blue: 0.251),
      previewSurface: Color(red: 0.231, green: 0.259, blue: 0.322),
      previewAccent: Color(red: 0.533, green: 0.753, blue: 0.816),
      previewSecondary: Color(red: 0.639, green: 0.745, blue: 0.549)
    ),
    OrfeoThemePreset(
      id: "everforest",
      name: "Everforest",
      subtitle: "Bosque salvia",
      backgroundStyle: "everforest",
      accentPreset: "sageGreen",
      previewBg: Color(red: 0.114, green: 0.145, blue: 0.133),
      previewSurface: Color(red: 0.165, green: 0.204, blue: 0.184),
      previewAccent: Color(red: 0.655, green: 0.753, blue: 0.502),
      previewSecondary: Color(red: 0.859, green: 0.737, blue: 0.498)
    ),
    OrfeoThemePreset(
      id: "rosePine",
      name: "Rosé Pine",
      subtitle: "Ciruela & rosa",
      backgroundStyle: "rosePine",
      accentPreset: "roseGold",
      previewBg: Color(red: 0.098, green: 0.090, blue: 0.141),
      previewSurface: Color(red: 0.149, green: 0.137, blue: 0.227),
      previewAccent: Color(red: 0.922, green: 0.737, blue: 0.729),
      previewSecondary: Color(red: 0.922, green: 0.435, blue: 0.573)
    ),
    OrfeoThemePreset(
      id: "obsidian",
      name: "Obsidiana",
      subtitle: "Orfeo clásico",
      backgroundStyle: "obsidian",
      accentPreset: "gold",
      previewBg: Color(red: 0.027, green: 0.027, blue: 0.035),
      previewSurface: Color(red: 0.086, green: 0.080, blue: 0.094),
      previewAccent: Color(red: 0.898, green: 0.765, blue: 0.482),
      previewSecondary: Color(red: 0.96, green: 0.94, blue: 0.89)
    ),
    OrfeoThemePreset(
      id: "pureBlack",
      name: "OLED Puro",
      subtitle: "Negro absoluto",
      backgroundStyle: "pureBlack",
      accentPreset: "crimson",
      previewBg: Color.black,
      previewSurface: Color(red: 0.075, green: 0.075, blue: 0.085),
      previewAccent: Color(red: 0.89, green: 0.31, blue: 0.35),
      previewSecondary: Color.white
    ),
  ]

  static func accentColor(for preset: String) -> Color {
    switch preset {
    case "ivory":
      return Color(red: 0.96, green: 0.94, blue: 0.89)
    case "crimson":
      return Color(red: 0.89, green: 0.31, blue: 0.35)
    case "emerald":
      return Color(red: 0.25, green: 0.78, blue: 0.56)
    case "sapphire":
      return Color(red: 0.36, green: 0.68, blue: 0.97)
    case "draculaPurple":
      return Color(red: 0.741, green: 0.576, blue: 0.976)  // #BD93F9
    case "draculaPink":
      return Color(red: 1.0, green: 0.475, blue: 0.776)    // #FF79C6
    case "cyberCyan":
      return Color(red: 0.243, green: 0.784, blue: 0.910)  // #3EC8E8
    case "cyberPink":
      return Color(red: 1.0, green: 0.345, blue: 0.651)    // #FF58A6
    case "tokyoBlue":
      return Color(red: 0.478, green: 0.635, blue: 0.969)  // #7AA2F7
    case "mochaMauve":
      return Color(red: 0.796, green: 0.651, blue: 0.969)  // #CBA6F7
    case "nordFrost":
      return Color(red: 0.533, green: 0.753, blue: 0.816)  // #88C0D0
    case "sageGreen":
      return Color(red: 0.655, green: 0.753, blue: 0.502)  // #A7C080
    case "roseGold":
      return Color(red: 0.922, green: 0.737, blue: 0.729)  // #EBBCBA
    default:  // "gold" — Oro Renacentista
      return Color(red: 0.898, green: 0.765, blue: 0.482)
    }
  }

  static func backgroundColor(for style: String) -> Color {
    switch style {
    case "pureBlack":
      return Color.black
    case "graphite":
      return Color(red: 0.067, green: 0.075, blue: 0.094)
    case "dracula":
      return Color(red: 0.157, green: 0.165, blue: 0.212)  // #282A36
    case "cyberpunk":
      return Color(red: 0.047, green: 0.063, blue: 0.118)  // #0C101E
    case "tokyoNight":
      return Color(red: 0.102, green: 0.106, blue: 0.149)  // #1A1B26
    case "catppuccin":
      return Color(red: 0.118, green: 0.118, blue: 0.180)  // #1E1E2E
    case "nord":
      return Color(red: 0.180, green: 0.204, blue: 0.251)  // #2E3440
    case "everforest":
      return Color(red: 0.114, green: 0.145, blue: 0.133)  // #1D2522
    case "rosePine":
      return Color(red: 0.098, green: 0.090, blue: 0.141)  // #191724
    default:  // "obsidian"
      return Color(red: 0.027, green: 0.027, blue: 0.035)
    }
  }

  static func surfaceColor(for style: String) -> Color {
    switch style {
    case "pureBlack":
      return Color(red: 0.075, green: 0.075, blue: 0.085)
    case "graphite":
      return Color(red: 0.11, green: 0.12, blue: 0.15)
    case "dracula":
      return Color(red: 0.220, green: 0.231, blue: 0.298)  // #383B4C
    case "cyberpunk":
      return Color(red: 0.082, green: 0.110, blue: 0.192).opacity(0.84)
    case "tokyoNight":
      return Color(red: 0.141, green: 0.157, blue: 0.231)  // #24283B
    case "catppuccin":
      return Color(red: 0.180, green: 0.184, blue: 0.267)  // #2E2F44
    case "nord":
      return Color(red: 0.231, green: 0.259, blue: 0.322)  // #3B4252
    case "everforest":
      return Color(red: 0.165, green: 0.204, blue: 0.184)  // #2A342F
    case "rosePine":
      return Color(red: 0.149, green: 0.137, blue: 0.227)  // #26233A
    default:  // "obsidian"
      return Color(red: 0.086, green: 0.080, blue: 0.094)
    }
  }

  #if canImport(UIKit) && !os(watchOS)
  static func accentUIColor(for preset: String) -> UIColor {
    switch preset {
    case "ivory":
      return UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)
    case "crimson":
      return UIColor(red: 0.89, green: 0.31, blue: 0.35, alpha: 1.0)
    case "emerald":
      return UIColor(red: 0.25, green: 0.78, blue: 0.56, alpha: 1.0)
    case "sapphire":
      return UIColor(red: 0.36, green: 0.68, blue: 0.97, alpha: 1.0)
    case "draculaPurple":
      return UIColor(red: 0.741, green: 0.576, blue: 0.976, alpha: 1.0)
    case "draculaPink":
      return UIColor(red: 1.0, green: 0.475, blue: 0.776, alpha: 1.0)
    case "cyberCyan":
      return UIColor(red: 0.243, green: 0.784, blue: 0.910, alpha: 1.0)
    case "cyberPink":
      return UIColor(red: 1.0, green: 0.345, blue: 0.651, alpha: 1.0)
    case "tokyoBlue":
      return UIColor(red: 0.478, green: 0.635, blue: 0.969, alpha: 1.0)
    case "mochaMauve":
      return UIColor(red: 0.796, green: 0.651, blue: 0.969, alpha: 1.0)
    case "nordFrost":
      return UIColor(red: 0.533, green: 0.753, blue: 0.816, alpha: 1.0)
    case "sageGreen":
      return UIColor(red: 0.655, green: 0.753, blue: 0.502, alpha: 1.0)
    case "roseGold":
      return UIColor(red: 0.922, green: 0.737, blue: 0.729, alpha: 1.0)
    default:
      return UIColor(red: 0.898, green: 0.765, blue: 0.482, alpha: 1.0)
    }
  }

  static func applyGlobalBarAppearance(accentPreset: String? = nil, backgroundStyle: String? = nil) {
    let preset = accentPreset ?? UserDefaults.standard.string(forKey: UserDefaultsKeys.orfeoAccentPreset) ?? "gold"
    let bg = backgroundStyle ?? UserDefaults.standard.string(forKey: UserDefaultsKeys.orfeoBackgroundStyle) ?? "obsidian"

    let accent = accentUIColor(for: preset)
    let barBg: UIColor = {
      switch bg {
      case "pureBlack": return UIColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 0.97)
      case "graphite": return UIColor(red: 0.08, green: 0.09, blue: 0.115, alpha: 0.97)
      case "dracula": return UIColor(red: 0.133, green: 0.141, blue: 0.184, alpha: 0.97)
      case "cyberpunk": return UIColor(red: 0.045, green: 0.062, blue: 0.118, alpha: 0.95)
      case "tokyoNight": return UIColor(red: 0.086, green: 0.090, blue: 0.133, alpha: 0.97)
      case "catppuccin": return UIColor(red: 0.094, green: 0.094, blue: 0.145, alpha: 0.97)
      case "nord": return UIColor(red: 0.153, green: 0.176, blue: 0.220, alpha: 0.97)
      case "everforest": return UIColor(red: 0.094, green: 0.122, blue: 0.110, alpha: 0.97)
      case "rosePine": return UIColor(red: 0.086, green: 0.078, blue: 0.125, alpha: 0.97)
      default: return UIColor(red: 0.055, green: 0.051, blue: 0.062, alpha: 0.97)
      }
    }()

    let tabAppearance = UITabBarAppearance()
    if #available(iOS 26.0, *) {
      tabAppearance.configureWithDefaultBackground()
    } else {
      tabAppearance.configureWithOpaqueBackground()
      tabAppearance.backgroundColor = barBg
      tabAppearance.shadowColor = accent.withAlphaComponent(0.18)
    }

    let inactive = UIColor(red: 0.65, green: 0.62, blue: 0.58, alpha: 1.0)
    for itemAppearance in [
      tabAppearance.stackedLayoutAppearance,
      tabAppearance.inlineLayoutAppearance,
      tabAppearance.compactInlineLayoutAppearance,
    ] {
      itemAppearance.normal.iconColor = inactive
      itemAppearance.normal.titleTextAttributes = [.foregroundColor: inactive]
      itemAppearance.selected.iconColor = accent
      itemAppearance.selected.titleTextAttributes = [.foregroundColor: accent]
    }

    UITabBar.appearance().standardAppearance = tabAppearance
    UITabBar.appearance().scrollEdgeAppearance = tabAppearance
    UITabBar.appearance().tintColor = accent

    let navAppearance = UINavigationBarAppearance()
    navAppearance.configureWithDefaultBackground()
    navAppearance.backgroundColor = barBg.withAlphaComponent(0.92)
    navAppearance.titleTextAttributes = [.foregroundColor: UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)]
    navAppearance.largeTitleTextAttributes = [.foregroundColor: UIColor(red: 0.96, green: 0.94, blue: 0.89, alpha: 1.0)]
    UINavigationBar.appearance().standardAppearance = navAppearance
    UINavigationBar.appearance().scrollEdgeAppearance = navAppearance
    UINavigationBar.appearance().tintColor = accent
  }
  #endif
}

/// Rich full-screen theme background: renders custom Cyberpunk artwork for "cyberpunk",
/// signature ambient glows for Dracula / Tokyo Night / Catppuccin / Nord / Everforest / Rosé Pine,
/// and clean solid dark OLED for Obsidian / Pure Black / Graphite.
struct OrfeoThemeBackgroundView: View {
  let style: String

  var body: some View {
    ZStack {
      OrfeoTheme.backgroundColor(for: style)

      if style == "cyberpunk" {
        GeometryReader { geo in
          Image("CyberpunkBg")
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .opacity(0.46)
        }
        LinearGradient(
          colors: [
            Color(red: 0.047, green: 0.063, blue: 0.118).opacity(0.32),
            Color(red: 0.047, green: 0.063, blue: 0.118).opacity(0.76),
            Color(red: 0.047, green: 0.063, blue: 0.118).opacity(0.94),
          ],
          startPoint: .top,
          endPoint: .bottom
        )
      } else if let glow = ambientGlowColors(for: style) {
        RadialGradient(
          colors: [glow.primary.opacity(0.22), Color.clear],
          center: .topLeading,
          startRadius: 10,
          endRadius: 340
        )
        RadialGradient(
          colors: [glow.secondary.opacity(0.16), Color.clear],
          center: .topTrailing,
          startRadius: 10,
          endRadius: 320
        )
      }
    }
    .ignoresSafeArea()
    .allowsHitTesting(false)
  }

  private func ambientGlowColors(for style: String) -> (primary: Color, secondary: Color)? {
    switch style {
    case "dracula":
      return (Color(red: 0.741, green: 0.576, blue: 0.976), Color(red: 1.0, green: 0.475, blue: 0.776))
    case "tokyoNight":
      return (Color(red: 0.478, green: 0.635, blue: 0.969), Color(red: 0.733, green: 0.604, blue: 0.969))
    case "catppuccin":
      return (Color(red: 0.796, green: 0.651, blue: 0.969), Color(red: 0.961, green: 0.761, blue: 0.906))
    case "nord":
      return (Color(red: 0.533, green: 0.753, blue: 0.816), Color(red: 0.639, green: 0.745, blue: 0.549))
    case "everforest":
      return (Color(red: 0.655, green: 0.753, blue: 0.502), Color(red: 0.859, green: 0.737, blue: 0.498))
    case "rosePine":
      return (Color(red: 0.922, green: 0.737, blue: 0.729), Color(red: 0.922, green: 0.435, blue: 0.573))
    default:
      return nil
    }
  }
}

extension UserDefaultsManager {
  static var orfeoAutoplayEnabled: Bool {
    get {
      if UserDefaults.standard.object(forKey: UserDefaultsKeys.orfeoAutoplayEnabled) == nil {
        return true
      }
      return UserDefaults.standard.bool(forKey: UserDefaultsKeys.orfeoAutoplayEnabled)
    }
    set {
      UserDefaults.standard.set(newValue, forKey: UserDefaultsKeys.orfeoAutoplayEnabled)
    }
  }
}

/// Lightweight persistent play history (last 50 played tracks) for "Escuchadas recientemente".
struct OrfeoHistoryEntry: Codable, Identifiable, Equatable {
  let id: String
  let title: String
  let artist: String
  let albumId: String
  let albumName: String
  let duration: Double
  let playedAt: Double
}

final class OrfeoPlayHistoryStore: ObservableObject {
  static let shared = OrfeoPlayHistoryStore()

  @Published private(set) var entries: [OrfeoHistoryEntry] = []

  private init() {
    load()
  }

  private func load() {
    guard let data = UserDefaults.standard.data(forKey: UserDefaultsKeys.orfeoPlayHistoryV1),
      let decoded = try? JSONDecoder().decode([OrfeoHistoryEntry].self, from: data)
    else { return }
    entries = decoded
  }

  private func save() {
    if let data = try? JSONEncoder().encode(entries) {
      UserDefaults.standard.set(data, forKey: UserDefaultsKeys.orfeoPlayHistoryV1)
    }
  }

  func record(
    id: String, title: String, artist: String, albumId: String, albumName: String, duration: Double
  ) {
    let cleanId = id.trimmingCharacters(in: .whitespacesAndNewlines)
    let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !cleanId.isEmpty, !cleanTitle.isEmpty else { return }

    DispatchQueue.main.async {
      self.entries.removeAll { $0.id == cleanId }
      let item = OrfeoHistoryEntry(
        id: cleanId,
        title: cleanTitle,
        artist: artist.isEmpty ? "Artista desconocido" : artist,
        albumId: albumId,
        albumName: albumName,
        duration: duration,
        playedAt: Date().timeIntervalSince1970
      )
      self.entries.insert(item, at: 0)
      if self.entries.count > 50 {
        self.entries = Array(self.entries.prefix(50))
      }
      self.save()
    }
  }

  func asSongs() -> [Song] {
    entries.map { e in
      Song(
        id: e.id,
        title: e.title,
        albumId: e.albumId,
        albumName: e.albumName,
        artist: e.artist,
        trackNumber: 0,
        discNumber: 0,
        bitRate: 0,
        sampleRate: 0,
        suffix: "",
        duration: e.duration,
        mediaFileId: e.id
      )
    }
  }
}
