//
//  ContentView.swift
//  flo
//
//  Created by rizaldy on 01/06/24.
//

import Combine
import NukeUI
import PulseUI
import SwiftUI

/// Debounces the sidebar-TabView detail-column measurement.
///
/// Committing every preference report straight into @State cascades
/// preference → state → full ContentView/TabView re-render on every tick of
/// a continuous window resize; the work per tick exceeds the tick interval
/// and the main thread never catches up (beachball until the drag ends).
/// Staging reports without touching view state and committing only after a
/// quiet window keeps resizes at the baseline single-pass cost; the player
/// recenters once, when the layout settles.
private final class DetailWidthDebouncer: ObservableObject {
  /// Last settled detail-column width (nil until the first quiet window).
  @Published var committed: CGFloat?
  private var task: Task<Void, Never>?
  /// Sub-point jitter that isn't worth a re-render.
  private let epsilon: CGFloat = 1
  /// Quiet window before a staged value is adopted.
  private let quietNanoseconds: UInt64 = 200_000_000

  func stage(_ width: CGFloat?) {
    guard let width, width.isFinite, width > 0 else { return }
    if let current = committed, abs(width - current) < epsilon {
      // Settled on the committed value — drop any pending commit so a
      // jittering layout can't keep re-rendering forever.
      task?.cancel()
      task = nil
      return
    }
    task?.cancel()
    task = Task { @MainActor [weak self] in
      guard let self else { return }
      try? await Task.sleep(nanoseconds: self.quietNanoseconds)
      guard !Task.isCancelled else { return }
      self.committed = width
    }
  }
}

/// Conditionally applies the floating player's horizontal swipe-to-close.
/// A bare `.gesture()` can't be toggled per platform without duplicating
/// the whole player chain, so this modifier no-ops where swipe-to-close
/// is disabled (Catalyst / iPadOS).
private struct SwipeToCloseModifier: ViewModifier {
  var enabled: Bool
  @Binding var offsetX: CGFloat
  @Binding var isSwipping: Bool
  var threshold: CGFloat
  var onClose: () -> Void

  func body(content: Content) -> some View {
    if enabled {
      content.gesture(
        DragGesture()
          .onChanged { value in
            let tx = value.translation.width
            guard tx.isFinite else { return }
            if tx < .zero {
              offsetX = tx
            }

            if abs(offsetX) > threshold, !isSwipping {
              isSwipping = true
            }
          }
          .onEnded { _ in
            if abs(offsetX) > threshold, isSwipping {
              onClose()
            }

            offsetX = .zero
            isSwipping = false
          }
      )
    } else {
      content
    }
  }
}

struct ContentView: View {
  @AppStorage(UserDefaultsKeys.enableDebug) private var enableDebug = false
  @AppStorage(UserDefaultsKeys.libraryViewV2) private var libraryViewV2Enabled = false
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var orfeoAccentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var orfeoBackgroundStyle = "obsidian"
  @AppStorage(UserDefaultsKeys.orfeoForceDarkMode) private var orfeoForceDarkMode = true
  @AppStorage(UserDefaultsKeys.orfeoShowLaunchSplash) private var orfeoShowLaunchSplash = true
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  @State private var isPlayerExpanded: Bool = false
  @State private var showOrfeoSplash: Bool = true
  @State private var orfeoSplashStatus: String = "Sincronizando tu biblioteca..."
  // Legacy: tabViewID previously drove `.id(tabViewID)` forced recreation.
  // Retained (unused) to keep git history / ABI stable; TabViews no longer use
  // .id — see defensive comment in baseTabView/sidebarTabView.
  @State private var tabViewID = UUID()

  @StateObject private var authViewModel = AuthViewModel()
  @State private var showLoginSheet = false
  @StateObject private var libraryRouter = LibraryRouter()
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var playerPresence = PlayerPresenceObserver()
  @StateObject private var albumViewModel = AlbumViewModel()
  @StateObject private var floooViewModel = FloooViewModel()
  @StateObject private var downloadViewModel = DownloadViewModel()
  @StateObject private var pinnedStore = PinnedStore()
  @StateObject private var inAppPurchaseManager = InAppPurchaseManager()

  @State private var floatingPlayerOffsetX: CGFloat = .zero
  @State private var isSwipping = false
  @State private var floatingSidePanel: FloatingPlayerPanel?
  @State private var lastSidePanel: FloatingPlayerPanel = .lyrics
  @Environment(\.dynamicTypeSize) private var systemDynamicTypeSize
  @State private var forcedDynamicTypeSize: DynamicTypeSize?
  // Live detail-column width of the sidebar TabView, reported by
  // `sidebarTabContent` via `DetailColumnWidthKey` and committed by
  // `detailWidthPipe` once the layout settles (debounced: committing every
  // report hangs the main thread during continuous window resizes).
  // Lets the floating player derive the real sidebar width instead of
  // guessing it, so the bar stays centered over the content column in
  // portrait, landscape, Stage Manager and collapsed-sidebar states.
  @StateObject private var detailWidthPipe = DetailWidthDebouncer()

  /// Preference carrying the measured detail-column width. Multiple tabs
  /// may report (TabView keeps neighbours mounted); every tab's content is
  /// forced to fill the detail column, so all reports agree — but a tab
  /// caught mid-transition can transiently report a narrower width, so the
  /// maximum wins instead of the first report. A narrow stray must never be
  /// allowed to inflate the derived sidebar width and throw the floating
  /// player off-center.
  private struct DetailColumnWidthKey: PreferenceKey {
    static var defaultValue: CGFloat? { nil }
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
      guard let next = nextValue() else { return }
      guard next.isFinite, next > 0 else { return }
      if let current = value {
        value = max(current, next)
      } else {
        value = next
      }
    }
  }

  var swipeThreshold: CGFloat = 150.0

  /// Horizontal swipe-to-close on the floating player is iPhone-only.
  /// Catalyst and iPadOS keep the bar (and its explicit stop button).
  private var allowSwipeToClose: Bool {
    #if targetEnvironment(macCatalyst)
      return false
    #else
      return UIDevice.current.userInterfaceIdiom == .phone
    #endif
  }

  // MARK: iPad sidebar adaptation — intentional stability
  // isPadSidebar is intentionally STABLE (device idiom + OS version only).
  // It does NOT observe horizontalSizeClass / geometry width. Swapping the
  // entire TabView between `sidebarTabView` (.sidebarAdaptable) and
  // `baseTabView` mid-resize recreates the UITabBarController while its
  // internal _UITabSidebar transitionCoordinator is in-flight, which is the
  // suspected EXC_BAD_ACCESS during Stage Manager / Slide Over resize.
  // iOS 18's .sidebarAdaptable already collapses internally (sidebar ↔ top
  // bar) without swapping view identity; the floating-player offset helper
  // `estimatedSidebarWidth` already returns 0 below 600pt to follow that
  // collapse. Keeping this bool stable avoids the cross-identity crash.
  private var isPadSidebar: Bool {
    #if targetEnvironment(macCatalyst)
      if #available(iOS 18.0, *) {
        return true
      }
      return false
    #else
      guard UIDevice.current.userInterfaceIdiom == .pad else { return false }
      if #available(iOS 18.0, *) {
        return true
      }
      return false
    #endif
  }

  // MARK: - FLO-36 tab clamp (single source of truth, mirrors TabView gates)
  private var availableTabs: Set<AppTab> {
    flo.availableTabs(
      isPadSidebar: isPadSidebar,
      isLoggedIn: authViewModel.isLoggedIn,
      libraryViewV2Enabled: libraryViewV2Enabled,
      isDebugEnabled: enableDebug,
      pinnedItems: pinnedStore.items
    )
  }

  private func clampSelection() {
    libraryRouter.clampSelection(to: availableTabs)
  }

  // MARK: - FLO-36 render-time clamp
  // The TabView selection binding normalizes on read, so the TabView never
  // observes a selection that isn't rendered — not even for the single diff
  // pass between a tab-removing state change (v2 toggle, logout, debug
  // toggle) and its `onChange` repair, during which a live-resize UIKit
  // rebuild (`_tabs_rebuildTabBarItemsAnimated:`) would insert nil and abort.
  // The `onChange` clamps below are kept as belt-and-braces: they persist the
  // correction back into the router so state converges, not just the view.
  private var clampedSelection: Binding<AppTab> {
    Binding(
      get: { clampedSelectionValue(libraryRouter.selectedTab, available: availableTabs) },
      set: { libraryRouter.selectedTab = $0 }
    )
  }

  private func estimatedSidebarWidth(for totalWidth: CGFloat) -> CGFloat {
    guard totalWidth.isFinite, totalWidth > 0 else { return 0 }
    // Sidebar collapses to overlay / hidden below ~600pt (Stage Manager narrow
    // or iPad Slide Over). No shift when collapsed to avoid offset artifacts.
    guard totalWidth >= 600 else { return 0 }
    // System sidebarAdaptable width is ~320pt on iPad and ~260pt on Catalyst
    // (not 104) — under-estimating leaves the floating player shifted left of
    // the content column. This is only the pre-measurement fallback (see
    // `resolvedSidebarWidth`); cap to 45% of window so very narrow Stage
    // Manager windows never over-shift and the value stays finite.
    #if targetEnvironment(macCatalyst)
      let raw: CGFloat = 260
    #else
      let raw: CGFloat = 320
    #endif
    let capped = min(raw, max(0, totalWidth * 0.45))
    return capped.isFinite ? capped : 0
  }

  /// Sidebar width derived from the live detail-column measurement.
  ///
  /// `detail = TabView width − sidebar`, and TabView width is
  /// `totalWidth − appliedTrailingInset` (the trailing inset reserves the
  /// side panel's column), so `sidebar = totalWidth − inset − detail`.
  /// When the sidebar collapses to an overlay (narrow Stage Manager /
  /// Slide Over) the detail fills the TabView and this yields 0 — no
  /// width threshold needed. Falls back to `estimatedSidebarWidth` until
  /// the first measurement arrives.
  private func resolvedSidebarWidth(totalWidth: CGFloat, appliedTrailingInset: CGFloat) -> CGFloat {
    if let detail = detailWidthPipe.committed,
      detail.isFinite, detail > 0,
      totalWidth.isFinite, totalWidth > 0,
      appliedTrailingInset.isFinite, appliedTrailingInset >= 0,
      detail <= totalWidth
    {
      let derived = totalWidth - appliedTrailingInset - detail
      if derived.isFinite {
        // Same 45% cap as the estimate: a stale/partial measurement must
        // never shove the floating player across the window.
        return min(max(derived, 0), totalWidth * 0.45)
      }
    }
    return estimatedSidebarWidth(for: totalWidth)
  }

  private var sidebarUsername: String {
    if let name = authViewModel.user?.username, !name.isEmpty { return name }
    if !authViewModel.username.isEmpty { return authViewModel.username }
    return "Offline"
  }

  #if targetEnvironment(macCatalyst)
    private func updateCatalystWindowTitle() {
      let title: String
      if case .pinned(let item) = libraryRouter.selectedTab {
        // Resolve against the live library: legacy pins may carry an empty
        // or stale cached name. displayName falls back to the stored name,
        // then the raw id, so pinned tabs always show just the item title.
        let resolved = albumViewModel.displayName(for: item)
        title = resolved.isEmpty ? "Pinned" : resolved
      } else {
        title = Self.windowTitle(for: libraryRouter.selectedTab)
      }
      UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }
        .forEach { $0.title = title }
    }

    private static func windowTitle(for tab: AppTab) -> String {
      switch tab {
      case .home: return "Home"
      case .library: return "Library"
      case .libraryAlbums: return "Albums"
      case .libraryArtists: return "Artists"
      case .likedSongs: return "Liked Songs"
      case .playlists: return "Playlists"
      case .songs: return "Songs"
      case .radios: return "Radios"
      case .downloads: return "Downloads"
      case .preferences: return "Preferences"
      case .debug: return "Debug"
      case .search: return "Search"
      // Pinned titles resolve against the live library in updateCatalystWindowTitle;
      // this is the pre-library-load fallback.
      case .pinned(let item): return item.name.isEmpty ? "Pinned" : item.name
      }
    }
  #endif

  private func floatingPlayerContentCenterOffsetX(totalWidth: CGFloat) -> CGFloat {
    guard isPadSidebar else { return 0 }
    guard totalWidth.isFinite, totalWidth > 0 else { return 0 }
    let w = estimatedSidebarWidth(for: totalWidth)
    guard w.isFinite, w > 0 else { return 0 }
    let off = -w / 2
    return off.isFinite ? off : 0
  }

  private func toggleSidePanel() {
    withAnimation(.spring(duration: 0.26, bounce: 0.08)) {
      if floatingSidePanel != nil {
        lastSidePanel = floatingSidePanel ?? .lyrics
        floatingSidePanel = nil
      } else {
        floatingSidePanel = lastSidePanel
      }
    }
  }

  @ViewBuilder
  var baseBackgroundView: some View {
    OrfeoTheme.backgroundColor(for: orfeoBackgroundStyle)
      .ignoresSafeArea()
  }

  @ViewBuilder
  private var rootTabView: some View {
    Group {
      if isPadSidebar {
        if #available(iOS 18.0, *) {
          sidebarTabView
            .tabViewStyle(.sidebarAdaptable)
        } else {
          baseTabView
        }
      } else {
        baseTabView
      }
    }
    .sheet(isPresented: $showLoginSheet) {
      Login(viewModel: authViewModel, showLoginSheet: $showLoginSheet)
    }
  }

  var baseTabView: some View {
    Group {
      if libraryViewV2Enabled {
        if #available(iOS 26.0, *) {
          TabView(selection: clampedSelection) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
              HomeView(viewModel: authViewModel)
                .environmentObject(floooViewModel)
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(libraryRouter)
            }
            Tab("Library", systemImage: "circle.grid.2x2", value: AppTab.library) {
              LibraryView(viewModel: albumViewModel)
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(libraryRouter)
                .environmentObject(authViewModel)
                .onAppear { albumViewModel.fetchAlbums() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
              LibrarySearchTabView()
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(authViewModel)
            }
            Tab("Preferences", systemImage: "gear", value: AppTab.preferences) {
              PreferencesView(authViewModel: authViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(floooViewModel)
                .environmentObject(inAppPurchaseManager)
            }
            if UserDefaultsManager.enableDebug {
              Tab("Debug", systemImage: "terminal", value: AppTab.debug) { ConsoleView() }
            }
          }
        } else if #available(iOS 18.0, *) {
          TabView(selection: clampedSelection) {
            Tab("Home", systemImage: "house", value: AppTab.home) {
              HomeView(viewModel: authViewModel)
                .environmentObject(floooViewModel)
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(libraryRouter)
            }
            Tab("Library", systemImage: "circle.grid.2x2", value: AppTab.library) {
              LibraryView(viewModel: albumViewModel)
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(libraryRouter)
                .environmentObject(authViewModel)
                .onAppear { albumViewModel.fetchAlbums() }
            }
            Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
              LibrarySearchTabView()
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(authViewModel)
            }
            Tab("Preferences", systemImage: "gear", value: AppTab.preferences) {
              PreferencesView(authViewModel: authViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(floooViewModel)
                .environmentObject(inAppPurchaseManager)
            }
            if UserDefaultsManager.enableDebug {
              Tab("Debug", systemImage: "terminal", value: AppTab.debug) { ConsoleView() }
            }
          }
        } else {
          TabView(selection: clampedSelection) {
            HomeView(viewModel: authViewModel).tabItem { Label("Home", systemImage: "house") }
              .tag(AppTab.home)
              .environmentObject(floooViewModel).environmentObject(albumViewModel).environmentObject(playerViewModel).environmentObject(downloadViewModel).environmentObject(libraryRouter)
            LibraryView(viewModel: albumViewModel).tabItem { Label("Library", systemImage: "circle.grid.2x2") }
              .tag(AppTab.library)
              .environmentObject(albumViewModel).environmentObject(playerViewModel).environmentObject(downloadViewModel).environmentObject(libraryRouter).environmentObject(authViewModel)
            LibrarySearchTabView().tabItem { Label("Search", systemImage: "magnifyingglass") }
              .tag(AppTab.search)
              .environmentObject(albumViewModel).environmentObject(playerViewModel).environmentObject(downloadViewModel).environmentObject(authViewModel)
            PreferencesView(authViewModel: authViewModel).tabItem { Label("Preferences", systemImage: "gear") }
              .tag(AppTab.preferences)
              .environmentObject(playerViewModel).environmentObject(floooViewModel).environmentObject(inAppPurchaseManager)
            if UserDefaultsManager.enableDebug {
              ConsoleView().tabItem { Label("Debug", systemImage: "terminal") }.tag(AppTab.debug)
            }
          }
        }
      } else {
        TabView(selection: clampedSelection) {
          HomeView(viewModel: authViewModel).tabItem { Label("Home", systemImage: "house") }
            .tag(AppTab.home)
            .environmentObject(floooViewModel).environmentObject(albumViewModel).environmentObject(playerViewModel).environmentObject(downloadViewModel).environmentObject(libraryRouter)
          if authViewModel.isLoggedIn {
            LibraryView(viewModel: albumViewModel).tabItem { Label("Library", systemImage: "circle.grid.2x2") }
              .tag(AppTab.library)
              .environmentObject(albumViewModel).environmentObject(playerViewModel).environmentObject(downloadViewModel).environmentObject(libraryRouter)
              .onAppear { albumViewModel.fetchAlbums() }
          }
          DownloadsView(viewModel: albumViewModel).tabItem { Label("Downloads", systemImage: "arrow.down.circle") }
            .tag(AppTab.downloads)
            .environmentObject(playerViewModel).environmentObject(downloadViewModel)
            .onAppear { albumViewModel.fetchDownloadedAlbums() }
            .badge(downloadViewModel.getRemainingDownloadItems())
          PreferencesView(authViewModel: authViewModel).tabItem { Label("Preferences", systemImage: "gear") }
            .tag(AppTab.preferences)
            .environmentObject(playerViewModel).environmentObject(floooViewModel).environmentObject(inAppPurchaseManager)
          if UserDefaultsManager.enableDebug {
            ConsoleView().tabItem { Label("Debug", systemImage: "terminal") }.tag(AppTab.debug)
          }
        }
      }
    }
    // Defensive: removed .id(tabViewID) forced recreation.
    // The previous `.id(tabViewID)` + `tabViewID = UUID()` on every
    // enableDebug/library toggle nuked the TabView's UIKit controller
    // (UITabBarController/_UITabSidebar) mid-transition. SwiftUI can diff
    // the conditional Debug tab without destroying the container.
    // No manual downloads fallback here: clampSelection() already covers it
    // via the availableTabs single source of truth (FLO-36).
    .onChange(of: libraryViewV2Enabled) { _ in clampSelection() }
    .onChange(of: authViewModel.isLoggedIn) { _ in clampSelection() }
    .onChange(of: enableDebug) { _ in clampSelection() }
  }

  /// Wraps a tab's content with per-tab chrome.
  ///
  /// The floating player deliberately does **not** live here: an overlay inside
  /// each tab's content is torn down and re-created with that tab — and
  /// duplicated across the tabs `TabView` keeps mounted — which reads as the
  /// whole player bar blinking. It is mounted once beside `rootTabView` in
  /// `body` instead, where tab hierarchy churn cannot reach it.
  ///
  /// The wrapper does report the detail-column width (via
  /// `DetailColumnWidthKey`) so the floating player can derive the real
  /// sidebar width and stay centered over the content column. Every tab in
  /// `sidebarTabView` goes through here, so the measurement tracks the
  /// live layout (rotation, Stage Manager, collapse) on all of them.
  @available(iOS 18.0, *)
  func sidebarTabContent<Content: View>(_ content: Content) -> some View {
    // The frame forces the background reader to span the full detail
    // column even when a tab's root view is intrinsically narrower (e.g.
    // centered content): without it the reader reports the content width,
    // the derived sidebar width comes out too large, and the floating
    // player sits off-center until a full-width tab (like Home) re-reports.
    content
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(
        GeometryReader { proxy in
          let w = proxy.size.width
          Color.clear.preference(
            key: DetailColumnWidthKey.self,
            value: (w.isFinite && w > 0) ? w : nil
          )
        }
      )
  }

  // Pinned tabs each own a NavigationStack: AlbumView links to its artist
  // and ArtistDetailView links to its albums, both of which are inert
  // without a navigation context.
  @available(iOS 18.0, *)
  private func pinnedSidebarDestination(_ item: PinnedItem) -> some View {
    Group {
      switch item.kind {
      case .album:
        NavigationStack {
          if let album = albumViewModel.albumForNavigation(
            id: item.refId, name: item.name, artist: item.subtitle)
          {
            AlbumView(viewModel: albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .catalystAwareNavigationTitle(
                albumViewModel.displayName(for: item), displayMode: .inline)
              .onAppear {
                albumViewModel.setActiveAlbum(album: album)
              }
          } else {
            Text("Album unavailable")
              .foregroundColor(.secondary)
          }
        }
      case .artist:
        NavigationStack {
          if let artist = albumViewModel.artistForNavigation(id: item.refId, name: item.name) {
            ArtistDetailView(artist: artist)
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .catalystAwareNavigationTitle(
                albumViewModel.displayName(for: item), displayMode: .inline)
          } else {
            Text("Artist unavailable")
              .foregroundColor(.secondary)
          }
        }
      case .playlist:
        NavigationStack {
          let playlist = albumViewModel.playlistForNavigation(id: item.refId, name: item.name)
          PlaylistDetailView()
            .environmentObject(albumViewModel)
            .environmentObject(playerViewModel)
            .environmentObject(downloadViewModel)
            .catalystAwareNavigationTitle(
              albumViewModel.displayName(for: item), displayMode: .inline)
            .onAppear {
              albumViewModel.setActivePlaylist(playlist: playlist)
            }
        }
      }
    }
  }

  @available(iOS 18.0, *)
  var sidebarTabView: some View {
    TabView(selection: clampedSelection) {
#if targetEnvironment(macCatalyst)
      Tab("Home", systemImage: "house", value: AppTab.home) {
        sidebarTabContent(
          HomeView(viewModel: authViewModel)
            .environmentObject(floooViewModel)
            .environmentObject(albumViewModel)
            .environmentObject(playerViewModel)
            .environmentObject(downloadViewModel)
            .environmentObject(libraryRouter)
        )
      }
#else
      Tab("Home", systemImage: "house", value: AppTab.home) {
        sidebarTabContent(
          HomeView(viewModel: authViewModel)
            .environmentObject(floooViewModel)
            .environmentObject(albumViewModel)
            .environmentObject(playerViewModel)
            .environmentObject(downloadViewModel)
            .environmentObject(libraryRouter)
        )
      }
#endif

      if libraryViewV2Enabled {
        Tab("Library", systemImage: "circle.grid.2x2", value: AppTab.library) {
          sidebarTabContent(
            LibraryView(viewModel: albumViewModel)
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .environmentObject(libraryRouter)
              .environmentObject(authViewModel)
              .onAppear {
                albumViewModel.fetchAlbums()
              }
          )
        }
      }

      if !pinnedStore.items.isEmpty {
        TabSection("Pinned") {
          ForEach(pinnedStore.items) { item in
            Tab(
              albumViewModel.displayName(for: item), systemImage: item.kind.systemImage,
              value: AppTab.pinned(item)
            ) {
              sidebarTabContent(
                pinnedSidebarDestination(item)
              )
            }
            .contextMenu {
              Button {
                pinnedStore.unpin(item)
              } label: {
                Label(item.kind.toggleTitle(pinned: true), systemImage: "pin.slash")
              }
            }
          }
        }
      }

      if authViewModel.isLoggedIn || libraryViewV2Enabled {
        TabSection {

          Tab("Albums", systemImage: "square.grid.2x2", value: AppTab.libraryAlbums) {
            sidebarTabContent(
              AlbumsGridView()
                .environmentObject(albumViewModel)
                .environmentObject(playerViewModel)
                .environmentObject(downloadViewModel)
                .environmentObject(libraryRouter)
                .environmentObject(authViewModel)
            )
          }

          Tab("Artists", systemImage: "music.mic", value: AppTab.libraryArtists) {
            sidebarTabContent(
              NavigationStack(path: $libraryRouter.artistsPath) {
                ArtistsView(artists: albumViewModel.artists)
                  .navigationDestination(for: LibraryDestination.self) { destination in
                    LibraryDestinationView(
                      destination: destination,
                      albumViewModel: albumViewModel,
                      playerViewModel: playerViewModel,
                      downloadViewModel: downloadViewModel
                    )
                  }
                  .onAppear {
                    albumViewModel.getArtists()
                  }
              }
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .environmentObject(libraryRouter)
            )
          }

          Tab("Liked Songs", systemImage: "heart.fill", value: AppTab.likedSongs) {
            sidebarTabContent(
              NavigationStack {
                LikedSongsView()
                  .environmentObject(albumViewModel)
                  .environmentObject(downloadViewModel)
              }
            )
          }

          Tab("Playlists", systemImage: "music.note.list", value: AppTab.playlists) {
            sidebarTabContent(
              NavigationStack {
                PlaylistView()
                  .environmentObject(albumViewModel)
                  .environmentObject(playerViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear {
                    albumViewModel.getPlaylists()
                  }
              }
            )
          }

          Tab("Songs", systemImage: "music.note", value: AppTab.songs) {
            sidebarTabContent(
              NavigationStack {
                SongsView()
                  .environmentObject(albumViewModel)
                  .environmentObject(playerViewModel)
                  .environmentObject(downloadViewModel)
                  .onAppear {
                    albumViewModel.fetchAllSongs()
                  }
              }
            )
          }

          Tab("Radios", systemImage: "radio", value: AppTab.radios) {
            sidebarTabContent(
              NavigationStack {
                RadiosView()
                  .environmentObject(playerViewModel)
              }
            )
          }
        } header: {
          Text("Collections")
        }
      }

      if !libraryViewV2Enabled {
        Tab("Downloads", systemImage: "arrow.down.circle", value: AppTab.downloads) {
          sidebarTabContent(
            DownloadsView(viewModel: albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .onAppear {
                albumViewModel.fetchDownloadedAlbums()
              }
          )
        }
        .badge(downloadViewModel.getRemainingDownloadItems())
      }

      if libraryViewV2Enabled {
        Tab("Search", systemImage: "magnifyingglass", value: AppTab.search) {
          sidebarTabContent(
            LibrarySearchTabView()
              .environmentObject(albumViewModel)
              .environmentObject(playerViewModel)
              .environmentObject(downloadViewModel)
              .environmentObject(authViewModel)
          )
        }
      }

      Tab("Preferences", systemImage: "gear", value: AppTab.preferences) {
        sidebarTabContent(
          PreferencesView(authViewModel: authViewModel)
            .environmentObject(playerViewModel)
            .environmentObject(floooViewModel)
            .environmentObject(inAppPurchaseManager)
        )
      }

      if UserDefaultsManager.enableDebug {
        Tab("Debug", systemImage: "terminal", value: AppTab.debug) {
          sidebarTabContent(
            ConsoleView()
          )
        }
      }
    }
#if targetEnvironment(macCatalyst)
    .tabViewSidebarHeader {
      HStack(spacing: 20) {
        Image("logo")
          .resizable()
          .scaledToFit()
          .frame(width: 28, height: 28)
          .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        HStack(spacing: 10) {
          Text("flo")
            .customFont(.headline)
          if AppChannel.current != .store {
            Text(AppChannel.current.channelLabel)
              .font(.caption)
              .foregroundColor(.secondary)
          }
        }
      }
      .padding(.top, 2)
      .padding(.bottom, 24)
    }
    .tabViewSidebarBottomBar {
      Menu {
        if authViewModel.isLoggedIn {
          if let name = authViewModel.user?.name, !name.isEmpty {
            Text("Logged in as \(name)")
          }
          Button("Logout", role: .destructive) {
            authViewModel.logout()
          }
        } else {
          Button("Login…") {
            showLoginSheet = true
          }
        }
      } label: {
        HStack(spacing: 10) {
          Image(
            systemName: authViewModel.isLoggedIn
              ? "person.crop.circle.fill" : "person.crop.circle"
          )
          .foregroundColor(.secondary)
          Text(sidebarUsername)
            .customFont(.callout)
            .foregroundColor(.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
      }
    }
#endif
    // Defensive: same removal as baseTabView — no .id(tabViewID) recreation.
#if targetEnvironment(macCatalyst)
    .toolbar(.hidden, for: .tabBar)
    .toolbarBackground(.hidden, for: .tabBar)
#endif
    // No manual downloads fallback here: clampSelection() already covers it
    // via the availableTabs single source of truth (FLO-36).
    .onChange(of: libraryViewV2Enabled) { _ in clampSelection() }
    .onChange(of: authViewModel.isLoggedIn) { _ in clampSelection() }
    .onChange(of: enableDebug) { _ in clampSelection() }
  }

  var body: some View {
    GeometryReader { geometry in
      // Centralized safe geometry — all downstream math must use these,
      // never raw geometry.size or UIScreen directly (Stage Manager can
      // produce non-finite / zero / very short heights mid-resize).
      let safeWidth: CGFloat = (geometry.size.width.isFinite && geometry.size.width > 0) ? geometry.size.width : 0
      let safeHeight: CGFloat = (geometry.size.height.isFinite && geometry.size.height > 0) ? geometry.size.height : 0
      let safeBottom: CGFloat = geometry.safeAreaInsets.bottom.isFinite ? geometry.safeAreaInsets.bottom : 0
      let offScreenY: CGFloat = {
        #if targetEnvironment(macCatalyst)
          return safeHeight.isFinite && safeHeight > 0 ? safeHeight : 0
        #else
          // Use geometry height when available; falls back to screen height for initial layout.
          // Prevents mismatch during iPad multitasking/window resize where screen height != window height.
          if safeHeight > 0 { return safeHeight }
          let fb = UIScreen.main.bounds.height
          return (fb.isFinite && fb > 0) ? fb : 800
        #endif
      }()

      ZStack {
        baseBackgroundView

        if isPadSidebar {
          let rawPanelWidth: CGFloat = 380
          // No window-margin gutter: the panel sits flush against the content
          // and owns its own 1pt leading divider (see PlayerSidePanelView),
          // so the seam reads as panel padding — hovering the top bar never
          // reveals a contrasting empty strip the way a margin gap does.
          let panelGutter: CGFloat = 0
          // Clamp panel to window so very narrow Stage Manager windows never
          // overflow (panel + gutter capped to 45% of width, min 0).
          let sidePanelWidth: CGFloat = {
            guard safeWidth > 0 else { return rawPanelWidth }
            return min(rawPanelWidth, max(0, safeWidth * 0.45 - panelGutter))
          }()
          let trailingInset: CGFloat = {
            let v = sidePanelWidth + panelGutter
            return (v.isFinite && v >= 0) ? v : 0
          }()
          let isPanelVisible =
            floatingSidePanel != nil && playerPresence.hasNowPlaying
          let appliedTrailingInset: CGFloat = isPanelVisible ? trailingInset : 0
          // Measured sidebar inset: derived from the live detail-column
          // width (exact in portrait, landscape, Stage Manager and
          // collapsed-sidebar states), falling back to the static estimate
          // before the first measurement arrives.
          let sidebarInset: CGFloat = resolvedSidebarWidth(
            totalWidth: safeWidth, appliedTrailingInset: appliedTrailingInset)
          // Defensive: use isPanelVisible (Bool) as animation value — the
          // previous `value: floatingSidePanel` (enum) + duplicated outer &
          // inner spring both firing during geometry/WINDOW_RESIZE collided
          // with TabView's internal sidebarAdaptable animation. Single source
          // + transaction that suppresses animation when geometry is
          // non-finite/zero keeps the UITabSideBar coordinator stable.
          ZStack(alignment: .trailing) {
            rootTabView
              .environmentObject(pinnedStore)
              // Trailing inset reserves the panel's own column (flush, gutter 0).
              // The ZStack background below keeps the reserved strip on the
              // content background when the panel animates in/out.
              .padding(.trailing, isPanelVisible ? trailingInset : 0)
              .animation(
                .spring(duration: 0.26, bounce: 0.08), value: isPanelVisible
              )
              .transaction { t in
                if !safeWidth.isFinite || safeWidth == 0 {
                  t.animation = nil
                  t.disablesAnimations = true
                }
              }
              .frame(maxWidth: .infinity, maxHeight: .infinity)

            if isPanelVisible {
              PlayerSidePanelView(
                activePanel: $floatingSidePanel, viewModel: playerViewModel,
                albumViewModel: albumViewModel, sidePanelWidth: sidePanelWidth,
                onOpenLibraryDestination: openLibraryDestinationFromPlayer
              )
              .environmentObject(downloadViewModel)
              .frame(width: sidePanelWidth)
              .frame(maxHeight: .infinity, alignment: .top)
              .transition(.move(edge: .trailing).combined(with: .opacity))
              .zIndex(2)
            }

            // Single, tab-independent floating player (see `sidebarTabContent`).
            // The leading inset cancels the sidebar and the trailing inset the
            // side panel, so the bar keeps the content-column centering it had
            // as a per-tab overlay — without being torn down and re-created
            // with every tab's content (the "blinking" bar).
            VStack {
              Spacer()

              if playerPresence.hasNowPlaying {
                PadFloatingPlayerView(
                  viewModel: playerViewModel, activePanel: $floatingSidePanel,
                  albumViewModel: albumViewModel, pins: pinnedStore,
                  onOpenLibraryDestination: openLibraryDestinationFromPlayer)
                  #if targetEnvironment(macCatalyst)
                    .frame(maxWidth: 1080)
                  #else
                    .frame(maxWidth: 860)
                  #endif
                  .padding(.bottom, 20)
                  .padding(.leading, sidebarInset)
                  .padding(.trailing, appliedTrailingInset)
                  .opacity(playerPresence.hasNowPlaying ? 1 : 0)
                  .offset(x: floatingPlayerOffsetX.isFinite ? floatingPlayerOffsetX : 0)
                  .zIndex(10)
                  .modifier(
                    SwipeToCloseModifier(
                      enabled: allowSwipeToClose, offsetX: $floatingPlayerOffsetX,
                      isSwipping: $isSwipping, threshold: swipeThreshold
                    ) {
                      playerViewModel.destroyPlayerAndQueue()
                    }
                  )
              }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
          }
          .onPreferenceChange(DetailColumnWidthKey.self) { detailWidthPipe.stage($0) }
          .background(Color(.systemBackground).ignoresSafeArea())
          .animation(.spring(duration: 0.26, bounce: 0.08), value: isPanelVisible)
        } else {
          rootTabView
            .environmentObject(pinnedStore)
        }

        tabKeyboardShortcuts

        // Full-screen PlayerView — iPhone/non-pad only.
        if !isPadSidebar, playerPresence.hasNowPlaying {
          PlayerView(
            isExpanded: $isPlayerExpanded,
            viewModel: playerViewModel,
            albumViewModel: albumViewModel,
            onOpenLibraryDestination: openLibraryDestinationFromPlayer
          )
          .environmentObject(downloadViewModel)
          .ignoresSafeArea()
          .opacity(isPlayerExpanded ? 1 : 0)
          .allowsHitTesting(isPlayerExpanded)
          .accessibilityHidden(!isPlayerExpanded)
          .offset(y: isPlayerExpanded ? 0 : offScreenY + safeBottom + 40)
          .animation(.spring(response: 0.34, dampingFraction: 0.88), value: isPlayerExpanded)
        }

        if !isPadSidebar {
          VStack {
            Spacer()

            if playerPresence.hasNowPlaying {
              let isPad = UIDevice.current.userInterfaceIdiom == .pad
              let playerWidth: CGFloat? =
                isPad
                ? (safeWidth > 0 ? min(720, max(0, safeWidth - 32)) : 720)
                : (horizontalSizeClass == .regular ? 500 : nil)
              let rawCenterX = floatingPlayerContentCenterOffsetX(totalWidth: safeWidth)
              let playerCenterOffsetX: CGFloat = rawCenterX.isFinite ? rawCenterX : 0
              let playerBottomPadding: CGFloat = {
                #if targetEnvironment(macCatalyst)
                  24
                #else
                  return isPad ? 0 : 56
                #endif
              }()

              FloatingPlayerView(viewModel: playerViewModel) {
                withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                  self.isPlayerExpanded = true
                }
              }
              .frame(maxWidth: playerWidth ?? .infinity)
              .padding(.bottom, playerBottomPadding)
              .opacity(playerPresence.hasNowPlaying ? 1 : 0)
              .offset(
                x: playerCenterOffsetX.isFinite ? playerCenterOffsetX : 0,
                y: isPlayerExpanded ? offScreenY : 0
              )
              .animation(.spring(response: 0.34, dampingFraction: 0.88), value: isPlayerExpanded)
            }
          }
        }

        VStack {
          Spacer()
          OrfeoToastOverlay()
            .padding(.bottom, isPlayerExpanded ? 34 : (playerPresence.hasNowPlaying ? 128 : 66))
        }
        .zIndex(50)
        .allowsHitTesting(false)
      }
#if targetEnvironment(macCatalyst)
      // macOS: aggressively trim the big empty strip above content.
      // SceneDelegate hides the titlebar; also collapse the top safe area
      // so detail content starts near the window top. Navigation titles
      // and search remain functional (they are inside NavigationStack).
      .ignoresSafeArea(edges: .top)
#endif
    }
#if targetEnvironment(macCatalyst)
    // Catalyst minimum width: 900pt = 520pt max side panel + 10pt gutter + ~370pt main content.
    // Prevents the trailing panel from collapsing below its usable width on macOS; iPad unchanged.
    .frame(minWidth: 900)
#endif
    .dynamicTypeSize(forcedDynamicTypeSize ?? systemDynamicTypeSize)
    .tint(OrfeoTheme.accentColor(for: orfeoAccentPreset))
    .preferredColorScheme(orfeoForceDarkMode ? .dark : nil)
    .onChange(of: orfeoAccentPreset) { newPreset in
      #if os(iOS)
        OrfeoTheme.applyGlobalBarAppearance(accentPreset: newPreset, backgroundStyle: orfeoBackgroundStyle)
      #endif
    }
    .onChange(of: orfeoBackgroundStyle) { newBg in
      #if os(iOS)
        OrfeoTheme.applyGlobalBarAppearance(accentPreset: orfeoAccentPreset, backgroundStyle: newBg)
      #endif
    }
    .overlay {
      if showOrfeoSplash && orfeoShowLaunchSplash {
        OrfeoLaunchView(statusText: orfeoSplashStatus)
          .transition(.opacity)
          .zIndex(999)
      }
    }
    .onChange(of: floatingSidePanel) { _ in
      if let panel = floatingSidePanel {
        lastSidePanel = panel
      }
    }
    .onAppear {
      PlaybackCoordinator.shared.attach(playerViewModel: playerViewModel)
      if authViewModel.isLoggedIn {
        orfeoSplashStatus = "Precargando álbumes, playlists y canciones..."
        albumViewModel.fetchAlbums()
        albumViewModel.fetchAllSongs()
        albumViewModel.getPlaylists()
        albumViewModel.fetchStarredSongs()
        albumViewModel.fetchDownloadedAlbums()
        // Espera máxima 3.8s para no bloquear en modo avión / sin señal
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.8) {
          withAnimation(.easeOut(duration: 0.45)) {
            showOrfeoSplash = false
          }
        }
      } else {
        orfeoSplashStatus = "Bienvenido a Orfeo"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.1) {
          withAnimation(.easeOut(duration: 0.4)) {
            showOrfeoSplash = false
          }
        }
      }
      if CommandLine.arguments.contains("-UITestSearchTab") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
          // Guard: Search only exists with Library v2 on; never set a
          // selection the active TabView doesn't render (FLO-36).
          if availableTabs.contains(.search) {
            libraryRouter.selectedTab = .search
          }
        }
      }
      // FLO-36: clamp on appear in case persisted selection is stale after update.
      clampSelection()
      #if targetEnvironment(macCatalyst)
        updateCatalystWindowTitle()
      #endif
    }
    .onChange(of: albumViewModel.albums.count) { count in
      if showOrfeoSplash && count > 0 {
        orfeoSplashStatus = "\(count) álbumes listos"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) {
          withAnimation(.easeOut(duration: 0.45)) {
            showOrfeoSplash = false
          }
        }
      }
    }
    .onChange(of: authViewModel.isLoggedIn) { _ in clampSelection() }
    .onChange(of: libraryViewV2Enabled) { _ in clampSelection() }
    .onChange(of: enableDebug) { _ in clampSelection() }
    #if targetEnvironment(macCatalyst)
      .onChange(of: libraryRouter.selectedTab) { _ in
        updateCatalystWindowTitle()
        refreshCatalystHeader()
      }
      // Library loads after tab selection: re-resolve pinned window titles
      // once the data they derive from arrives (covers legacy pins with
      // empty cached names).
      .onChange(of: albumViewModel.albums.count) { _ in updateCatalystWindowTitle() }
      .onChange(of: albumViewModel.artists.count) { _ in updateCatalystWindowTitle() }
      .onChange(of: albumViewModel.playlists.count) { _ in updateCatalystWindowTitle() }
      .onChange(of: albumViewModel.downloadedAlbums.count) { _ in updateCatalystWindowTitle() }
      .onChange(of: authViewModel.isLoggedIn) { _ in refreshCatalystHeader() }
      .onChange(of: libraryViewV2Enabled) { _ in refreshCatalystHeader() }
    #endif
  }

  #if targetEnvironment(macCatalyst)
    /// Tabs build their navigation stacks lazily; re-run the compact-header
    /// pass after a tab switch (or a hierarchy rebuild) so new stacks get
    /// lifted too.
    private func refreshCatalystHeader() {
      SceneDelegate.settleCompactCatalystHeader()
      DispatchQueue.main.async {
        SceneDelegate.applyCompactCatalystHeaderToAllWindows()
      }
    }
  #endif

  @ViewBuilder
  var tabKeyboardShortcuts: some View {
    Group {
      if isPadSidebar {
        tabShortcut(.home, key: "1")
        conditionalShortcut(v2Tab: .library, legacyTab: .libraryAlbums, key: "2")
        conditionalShortcut(v2Tab: .libraryAlbums, legacyTab: .libraryArtists, key: "3")
        conditionalShortcut(v2Tab: .libraryArtists, legacyTab: .likedSongs, key: "4")
        conditionalShortcut(v2Tab: .likedSongs, legacyTab: .playlists, key: "5")
        conditionalShortcut(v2Tab: .playlists, legacyTab: .songs, key: "6")
        conditionalShortcut(v2Tab: .songs, legacyTab: .radios, key: "7")
        conditionalShortcut(v2Tab: .radios, legacyTab: nil, key: "8")
        tabShortcut(.debug, key: "0")
        tabShortcut(.preferences, key: ",")
        searchShortcut(key: "f")
        Button {
          toggleSidePanel()
        } label: {
          EmptyView()
        }
        .keyboardShortcut("b", modifiers: .command)
        fontScaleShortcut(key: "-", increase: false)
        fontScaleShortcut(key: "+", increase: true)
        fontScaleShortcut(key: "=", increase: true)
        fontResetShortcut()
      } else {
        tabShortcut(.home, key: "1")
        tabShortcut(.library, key: "2")
        conditionalShortcut(v2Tab: .search, legacyTab: .downloads, key: "3")
        tabShortcut(.preferences, key: "4")
        tabShortcut(.preferences, key: ",")
        searchShortcut(key: "f")
        fontScaleShortcut(key: "-", increase: false)
        fontScaleShortcut(key: "+", increase: true)
        fontScaleShortcut(key: "=", increase: true)
        fontResetShortcut()
      }
    }
    .frame(width: 0, height: 0)
    .opacity(0)
  }

  func tabShortcut(_ tab: AppTab, key: KeyEquivalent) -> some View {
    Button {
      if availableTabs.contains(tab) {
        libraryRouter.selectedTab = tab
      } else {
        libraryRouter.clampSelection(to: availableTabs)
      }
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func conditionalShortcut(v2Tab: AppTab, legacyTab: AppTab?, key: KeyEquivalent) -> some View {
    Button {
      let target: AppTab? = libraryViewV2Enabled ? v2Tab : legacyTab
      if let t = target {
        if availableTabs.contains(t) {
          libraryRouter.selectedTab = t
        } else {
          libraryRouter.clampSelection(to: availableTabs)
        }
      }
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func libraryOrAlbumsShortcut(key: KeyEquivalent) -> some View {
    Button {
      let t: AppTab = libraryViewV2Enabled ? .library : .libraryAlbums
      if availableTabs.contains(t) {
        libraryRouter.selectedTab = t
      } else {
        libraryRouter.clampSelection(to: availableTabs)
      }
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func albumsOrArtistsShortcut(key: KeyEquivalent) -> some View {
    Button {
      let t: AppTab = libraryViewV2Enabled ? .libraryAlbums : .libraryArtists
      if availableTabs.contains(t) {
        libraryRouter.selectedTab = t
      } else {
        libraryRouter.clampSelection(to: availableTabs)
      }
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func searchShortcut(key: KeyEquivalent) -> some View {
    Button {
      if availableTabs.contains(.search) {
        libraryRouter.selectedTab = .search
      } else {
        libraryRouter.clampSelection(to: availableTabs)
      }
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func fontScaleShortcut(key: KeyEquivalent, increase: Bool) -> some View {
    Button {
      let delta: Float = increase ? 0.05 : -0.05
      UserDefaultsManager.uiFontScale = UserDefaultsManager.uiFontScale + delta
    } label: {
      EmptyView()
    }
    .keyboardShortcut(key, modifiers: .command)
  }

  func fontResetShortcut() -> some View {
    Button {
      UserDefaultsManager.uiFontScale = 1.0
      forcedDynamicTypeSize = .large
    } label: {
      EmptyView()
    }
    .keyboardShortcut("0", modifiers: [.command, .shift])
  }

  func openLibraryDestinationFromPlayer(_ destination: LibraryDestination) {
    isPlayerExpanded = false

    let targetTab: AppTab
    switch destination {
    case .artist:
      if isPadSidebar {
        targetTab = .libraryArtists
      } else if authViewModel.isLoggedIn {
        targetTab = .library
      } else {
        targetTab = .home
      }
    case .album:
      targetTab = authViewModel.isLoggedIn ? .library : .home
    case .playlist:
      if isPadSidebar {
        targetTab = libraryViewV2Enabled ? .library : .home
      } else {
        targetTab = authViewModel.isLoggedIn ? .library : .home
      }
    }

    if availableTabs.contains(targetTab) {
      libraryRouter.selectedTab = targetTab
    } else {
      libraryRouter.clampSelection(to: availableTabs)
    }

    DispatchQueue.main.async {
      switch targetTab {
      case .libraryArtists:
        libraryRouter.artistsPath.append(destination)
      case .library:
        libraryRouter.libraryPath.append(destination)
      default:
        libraryRouter.homePath.append(destination)
      }
    }
  }
}

private enum SearchFilterScope: String, CaseIterable, Identifiable {
  case all = "Todo"
  case songs = "Canciones"
  case albums = "Álbumes"
  case artists = "Artistas"
  case playlists = "Playlists"
  case radios = "Radios"

  var id: String { rawValue }
}

private enum RecentSearchesStorage {
  private static let key = "orfeoRecentSearchQueries"

  static func load() -> [String] {
    UserDefaults.standard.stringArray(forKey: key) ?? []
  }

  static func save(_ query: String) -> [String] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= 2 else { return load() }
    var current = load().filter { $0.caseInsensitiveCompare(trimmed) != .orderedSame }
    current.insert(trimmed, at: 0)
    if current.count > 10 {
      current = Array(current.prefix(10))
    }
    UserDefaults.standard.set(current, forKey: key)
    return current
  }

  static func remove(_ query: String) -> [String] {
    let updated = load().filter { $0 != query }
    UserDefaults.standard.set(updated, forKey: key)
    return updated
  }

  static func clear() -> [String] {
    UserDefaults.standard.removeObject(forKey: key)
    return []
  }
}

struct LibrarySearchTabView: View {
  var wrapInNavigationStack: Bool = true

  @EnvironmentObject var albumViewModel: AlbumViewModel
  @EnvironmentObject var downloadViewModel: DownloadViewModel
  @EnvironmentObject var authViewModel: AuthViewModel
  private let playerViewModel = PlayerViewModel.shared
  @StateObject private var radiosViewModel = RadiosViewModel()
  @AppStorage(UserDefaultsKeys.orfeoAccentPreset) private var accentPreset = "gold"
  @AppStorage(UserDefaultsKeys.orfeoBackgroundStyle) private var backgroundStyle = "obsidian"
  @Environment(\.horizontalSizeClass) private var horizontalSizeClass

  @State private var searchText = ""
  @State private var debouncedQuery = ""
  @State private var debounceTask: Task<Void, Never>?
  @State private var selectedScope: SearchFilterScope = .all
  @State private var recentQueries: [String] = RecentSearchesStorage.load()

  @State private var offlineSongs: [Song] = []
  @State private var genres: [Genre] = []
  @State private var isLoadingGenres = false
  @State private var selectedGenre: Genre?
  @State private var genreAlbums: [Album] = []
  @State private var isLoadingGenreAlbums = false
  @State private var path = NavigationPath()

  private var columns: [GridItem] {
    if horizontalSizeClass == .regular { return Array(repeating: GridItem(.flexible()), count: 4) }
    else { return Array(repeating: GridItem(.flexible()), count: 2) }
  }

  private var isLoggedIn: Bool {
    if ProcessInfo.processInfo.arguments.contains("-UITestForceLoggedIn") { return true }
    return authViewModel.isLoggedIn
  }

  private func tintColor(for key: String) -> Color {
    let hue = Double(UInt(bitPattern: key.hashValue) % 360) / 360.0
    return Color(hue: hue, saturation: 0.28, brightness: 0.88)
  }

  private func scheduleQueryUpdate(_ newText: String) {
    debounceTask?.cancel()
    let trimmed = newText.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
      debouncedQuery = ""
      selectedScope = .all
      return
    }
    debounceTask = Task { @MainActor in
      try? await Task.sleep(nanoseconds: 120_000_000)
      guard !Task.isCancelled else { return }
      debouncedQuery = trimmed
    }
  }

  private func recordQueryInHistory() {
    let trimmed = debouncedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count >= 2 else { return }
    recentQueries = RecentSearchesStorage.save(trimmed)
  }

  private func songRowCard(_ song: Song, accent: Color, onTap: @escaping () -> Void) -> some View {
    let coverPath = albumViewModel.getAlbumCoverArt(
      id: song.albumId, artistName: song.artist, albumName: song.albumName)
    return HStack(spacing: 12) {
      OrfeoArtworkView(pathOrUrl: coverPath, size: 46, cornerRadius: 8)
      VStack(alignment: .leading, spacing: 2) {
        HStack(spacing: 5) {
          Text(song.title)
            .customFont(.subheadline)
            .fontWeight(.semibold)
            .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
            .lineLimit(1)
          if song.isExplicit {
            ExplicitBadge(size: .compact)
          }
        }
        Text("\(song.artist) · \(song.albumName)")
          .customFont(.caption1)
          .foregroundColor(.secondary)
          .lineLimit(1)
      }
      Spacer(minLength: 6)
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
        recordQueryInHistory()
        playerViewModel.playNext(song: song, contextName: "Búsqueda", isFromLocal: !isLoggedIn)
        OrfeoToastCenter.shared.show("Siguiente: \(song.title)", icon: "text.badge.plus")
      },
      onSecondary: !isLoggedIn ? nil : {
        OrfeoFavoriteHelper.toggleFavorite(
          songId: song.id,
          title: song.title,
          currentlyStarred: song.starred
        )
      }
    )
    .onTapGesture {
      UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
      OrfeoHaptics.light()
      recordQueryInHistory()
      onTap()
    }
    .contextMenu {
      QueueMenuButtons(
        player: playerViewModel, song: song, contextName: "Búsqueda",
        isFromLocal: !isLoggedIn)
    }
  }

  private func albumCard(_ album: Album) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      OrfeoArtworkView(
        pathOrUrl: albumViewModel.getAlbumCoverArt(id: album.id, albumCover: album.albumCover),
        size: 126,
        cornerRadius: 10
      )
      Text(album.name)
        .customFont(.caption1)
        .fontWeight(.bold)
        .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
        .lineLimit(1)
        .frame(width: 126, alignment: .leading)
      Text(album.albumArtist.isEmpty ? album.artist : album.albumArtist)
        .customFont(.caption2)
        .foregroundColor(.secondary)
        .lineLimit(1)
        .frame(width: 126, alignment: .leading)
    }
  }

  private func sectionHeader(title: String) -> some View {
    Text(title)
      .customFont(.headline)
      .fontWeight(.bold)
      .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, 16)
  }

  private func genreCell(_ genre: Genre) -> some View {
    ZStack(alignment: .bottomLeading) {
      RoundedRectangle(cornerRadius: 12, style: .continuous)
        .fill(tintColor(for: genre.name))
      LinearGradient(
        colors: [Color.black.opacity(0.62), Color.black.opacity(0.05)],
        startPoint: .bottom, endPoint: .top
      )
      .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
      Text(genre.name)
        .font(.custom("Plus Jakarta Sans", size: 17).weight(.bold))
        .foregroundColor(.white)
        .shadow(color: Color.black.opacity(0.50), radius: 2, x: 0, y: 1)
        .lineLimit(1)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .bottomLeading)
    }
    .frame(maxWidth: .infinity, minHeight: 104)
    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.12), lineWidth: 1))
  }

  private var filteredAlbums: [Album] {
    guard !debouncedQuery.isEmpty else { return [] }
    let source = isLoggedIn ? albumViewModel.albums : albumViewModel.downloadedAlbums
    return source.filter {
      $0.name.localizedCaseInsensitiveContains(debouncedQuery)
        || $0.artist.localizedCaseInsensitiveContains(debouncedQuery)
        || $0.albumArtist.localizedCaseInsensitiveContains(debouncedQuery)
    }
  }

  private var filteredArtists: [Artist] {
    guard isLoggedIn, !debouncedQuery.isEmpty else { return [] }
    return albumViewModel.artists.filter {
      $0.name.localizedCaseInsensitiveContains(debouncedQuery)
    }
  }

  private var filteredSongs: [Song] {
    guard !debouncedQuery.isEmpty else { return [] }
    let source = isLoggedIn ? albumViewModel.songs : offlineSongs
    return source.filter {
      $0.title.localizedCaseInsensitiveContains(debouncedQuery)
        || $0.artist.localizedCaseInsensitiveContains(debouncedQuery)
        || $0.albumName.localizedCaseInsensitiveContains(debouncedQuery)
    }
  }

  private var filteredPlaylists: [Playlist] {
    guard isLoggedIn, !debouncedQuery.isEmpty else { return [] }
    return albumViewModel.playlists.filter {
      $0.name.localizedCaseInsensitiveContains(debouncedQuery)
    }
  }

  private var filteredRadios: [Radio] {
    guard isLoggedIn, !debouncedQuery.isEmpty else { return [] }
    return radiosViewModel.radios.filter {
      $0.name.localizedCaseInsensitiveContains(debouncedQuery)
    }
  }

  private func fetchGenres() {
    if ProcessInfo.processInfo.arguments.contains("-UITestMockGenres") {
      genres = [Genre(name: "Rock"), Genre(name: "Pop"), Genre(name: "Jazz"), Genre(name: "Electronic"), Genre(name: "Hip-Hop")]
      isLoadingGenres = false
      return
    }
    let cacheKey = "search_genres"
    if let cached: [Genre] = LibraryCacheManager.shared.load([Genre].self, forKey: cacheKey), !cached.isEmpty {
      genres = cached
    }
    isLoadingGenres = genres.isEmpty
    AlbumService.shared.getGenres { result in
      DispatchQueue.main.async {
        isLoadingGenres = false
        switch result {
        case .success(let g):
          genres = g
          if !g.isEmpty {
            DispatchQueue.global(qos: .utility).async {
              LibraryCacheManager.shared.save(g, forKey: cacheKey)
            }
          }
        case .failure:
          if genres.isEmpty { genres = [] }
        }
      }
    }
  }

  @ViewBuilder
  private func topResultHeroCard(
    songs: [Song],
    albums: [Album],
    artists: [Artist],
    accent: Color,
    surface: Color
  ) -> some View {
    if let topArtist = artists.first,
      topArtist.name.localizedCaseInsensitiveContains(debouncedQuery),
      topArtist.name.caseInsensitiveCompare(debouncedQuery) == .orderedSame || songs.isEmpty
    {
      let artistImg = topArtist.mediumImageURL ?? topArtist.smallImageURL ?? topArtist.largeImageURL ?? ""
      let cover = albumViewModel.getArtistCoverArt(id: topArtist.id, imageURL: artistImg)
      NavigationLink {
        ArtistDetailView(artist: topArtist)
          .environmentObject(albumViewModel)
          .environmentObject(downloadViewModel)
      } label: {
        HStack(spacing: 14) {
          OrfeoArtworkView(pathOrUrl: cover, size: 74, cornerRadius: 37, placeholderIcon: "music.mic")
          VStack(alignment: .leading, spacing: 4) {
            Text("RESULTADO PRINCIPAL")
              .font(.system(size: 10, weight: .bold))
              .tracking(0.8)
              .foregroundColor(accent)
            Text(topArtist.name)
              .font(.title3.weight(.bold))
              .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
              .lineLimit(1)
            Text("Artista")
              .font(.caption.weight(.medium))
              .foregroundColor(.secondary)
          }
          Spacer()
          Image(systemName: "chevron.right")
            .foregroundColor(.secondary)
        }
        .padding(14)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(accent.opacity(0.24), lineWidth: 0.9))
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 16)
    } else if let topSong = songs.first {
      let cover = albumViewModel.getAlbumCoverArt(
        id: topSong.albumId, artistName: topSong.artist, albumName: topSong.albumName)
      Button {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        OrfeoHaptics.light()
        recordQueryInHistory()
        var pl = Playlist(name: "Búsqueda")
        pl.songs = songs
        playerViewModel.playBySong(idx: 0, item: pl, isFromLocal: !isLoggedIn)
      } label: {
        HStack(spacing: 14) {
          OrfeoArtworkView(pathOrUrl: cover, size: 74, cornerRadius: 10)
          VStack(alignment: .leading, spacing: 4) {
            Text("RESULTADO PRINCIPAL")
              .font(.system(size: 10, weight: .bold))
              .tracking(0.8)
              .foregroundColor(accent)
            Text(topSong.title)
              .font(.title3.weight(.bold))
              .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
              .lineLimit(1)
            Text("Canción · \(topSong.artist)")
              .font(.caption.weight(.medium))
              .foregroundColor(.secondary)
              .lineLimit(1)
          }
          Spacer()
          Image(systemName: "play.fill")
            .font(.system(size: 18, weight: .bold))
            .foregroundColor(.black)
            .frame(width: 44, height: 44)
            .background(accent)
            .clipShape(Circle())
        }
        .padding(14)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(accent.opacity(0.24), lineWidth: 0.9))
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 16)
    } else if let topAlbum = albums.first {
      let cover = albumViewModel.getAlbumCoverArt(id: topAlbum.id, albumCover: topAlbum.albumCover)
      NavigationLink {
        AlbumView(viewModel: albumViewModel)
          .environmentObject(downloadViewModel)
          .onAppear { albumViewModel.setActiveAlbum(album: topAlbum) }
      } label: {
        HStack(spacing: 14) {
          OrfeoArtworkView(pathOrUrl: cover, size: 74, cornerRadius: 10)
          VStack(alignment: .leading, spacing: 4) {
            Text("RESULTADO PRINCIPAL")
              .font(.system(size: 10, weight: .bold))
              .tracking(0.8)
              .foregroundColor(accent)
            Text(topAlbum.name)
              .font(.title3.weight(.bold))
              .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
              .lineLimit(1)
            Text("Álbum · \(topAlbum.artist)")
              .font(.caption.weight(.medium))
              .foregroundColor(.secondary)
              .lineLimit(1)
          }
          Spacer()
          Image(systemName: "chevron.right")
            .foregroundColor(.secondary)
        }
        .padding(14)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(accent.opacity(0.24), lineWidth: 0.9))
      }
      .buttonStyle(.plain)
      .padding(.horizontal, 16)
    }
  }

  @ViewBuilder
  private var searchContentView: some View {
    let accent = OrfeoTheme.accentColor(for: accentPreset)
    let surface = OrfeoTheme.surfaceColor(for: backgroundStyle)

    let songs = filteredSongs
    let albums = filteredAlbums
    let artists = filteredArtists
    let playlists = filteredPlaylists
    let radios = filteredRadios
    let anyMatch = !songs.isEmpty || !albums.isEmpty || !artists.isEmpty || !playlists.isEmpty || !radios.isEmpty

    ScrollView {
      if debouncedQuery.isEmpty {
        VStack(alignment: .leading, spacing: 18) {
          if !recentQueries.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              HStack {
                Text("Búsquedas recientes")
                  .customFont(.headline)
                  .fontWeight(.bold)
                Spacer()
                Button("Limpiar") {
                  OrfeoHaptics.light()
                  recentQueries = RecentSearchesStorage.clear()
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(accent)
              }
              .padding(.horizontal, 16)

              ForEach(recentQueries, id: \.self) { q in
                HStack(spacing: 12) {
                  Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(.secondary)
                  Text(q)
                    .font(.subheadline)
                    .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                    .lineLimit(1)
                  Spacer()
                  Button {
                    recentQueries = RecentSearchesStorage.remove(q)
                  } label: {
                    Image(systemName: "xmark")
                      .font(.system(size: 12, weight: .semibold))
                      .foregroundColor(.secondary)
                      .frame(width: 28, height: 28)
                  }
                  .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .contentShape(Rectangle())
                .onTapGesture {
                  OrfeoHaptics.light()
                  searchText = q
                  debouncedQuery = q
                }
              }
            }
          }

          if isLoadingGenres {
            ProgressView().frame(maxWidth: .infinity).padding(.top, 24)
          } else if !genres.isEmpty {
            Text("Explorar géneros")
              .customFont(.headline)
              .fontWeight(.bold)
              .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 10) {
              ForEach(genres) { genre in
                NavigationLink(value: genre) {
                  genreCell(genre)
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.horizontal)
          }
        }
        .padding(.top, 10)
        .playerBottomPadding(active: 95, inactive: 16)
      } else {
        VStack(alignment: .leading, spacing: 16) {
          // Spotify Filter Scope Chips
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
              ForEach(SearchFilterScope.allCases) { scope in
                let isSelected = selectedScope == scope
                Button {
                  OrfeoHaptics.selection()
                  withAnimation(.easeInOut(duration: 0.16)) {
                    selectedScope = scope
                  }
                } label: {
                  Text(scope.rawValue)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(isSelected ? .black : Color(red: 0.92, green: 0.90, blue: 0.85))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(isSelected ? accent : surface)
                    .clipShape(Capsule())
                    .overlay(
                      Capsule().stroke(isSelected ? accent : Color.white.opacity(0.1), lineWidth: 0.8)
                    )
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.horizontal, 16)
          }

          if !anyMatch {
            VStack(spacing: 14) {
              Image(systemName: "magnifyingglass")
                .font(.largeTitle)
                .foregroundColor(.secondary)
              Text("Sin resultados para \"\(debouncedQuery)\"")
                .customFont(.headline)
                .foregroundColor(.secondary)
              if isLoggedIn && NetworkMonitor.shared.isServerReachable {
                Button {
                  recordQueryInHistory()
                  albumViewModel.requestServerDownload(query: debouncedQuery)
                } label: {
                  HStack(spacing: 8) {
                    Image(systemName: "icloud.and.arrow.down.fill")
                      .font(.system(size: 15, weight: .bold))
                    Text("Descargar \"\(debouncedQuery)\" a Odiseo (FLAC)")
                      .font(.system(size: 13, weight: .bold))
                      .lineLimit(1)
                  }
                  .foregroundColor(.black)
                  .padding(.horizontal, 18)
                  .padding(.vertical, 11)
                  .background(Capsule().fill(accent))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
              }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 48)
            .padding(.horizontal, 20)
          } else {
            if selectedScope == .all {
              topResultHeroCard(
                songs: songs, albums: albums, artists: artists, accent: accent, surface: surface
              )
            }

            if (selectedScope == .all || selectedScope == .songs) && !songs.isEmpty {
              VStack(alignment: .leading, spacing: 8) {
                HStack {
                  sectionHeader(title: "Canciones")
                  Spacer()
                  if selectedScope == .all && songs.count > 5 {
                    Button {
                      OrfeoHaptics.selection()
                      withAnimation(.easeInOut(duration: 0.2)) { selectedScope = .songs }
                    } label: {
                      Text("Ver todo (\(songs.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accent)
                    }
                    .padding(.trailing, 16)
                  }
                }
                let visibleSongs = selectedScope == .songs ? songs : Array(songs.prefix(5))
                LazyVStack(spacing: 2) {
                  ForEach(Array(visibleSongs.enumerated()), id: \.element.id) { idx, song in
                    songRowCard(song, accent: accent) {
                      var pl = Playlist(name: "Búsqueda")
                      pl.songs = songs
                      playerViewModel.playBySong(idx: idx, item: pl, isFromLocal: !isLoggedIn)
                    }
                  }
                }
              }
            }

            if (selectedScope == .all || selectedScope == .albums) && !albums.isEmpty {
              VStack(alignment: .leading, spacing: 10) {
                HStack {
                  sectionHeader(title: "Álbumes")
                  Spacer()
                  if selectedScope == .all && albums.count > 10 {
                    Button {
                      OrfeoHaptics.selection()
                      withAnimation(.easeInOut(duration: 0.2)) { selectedScope = .albums }
                    } label: {
                      Text("Ver todo (\(albums.count))")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(accent)
                    }
                    .padding(.trailing, 16)
                  }
                }
                if selectedScope == .albums {
                  LazyVGrid(columns: columns, spacing: 12) {
                    ForEach(albums) { album in
                      NavigationLink {
                        AlbumView(viewModel: albumViewModel)
                          .environmentObject(downloadViewModel)
                          .onAppear { albumViewModel.setActiveAlbum(album: album) }
                      } label: {
                        AlbumsView(viewModel: albumViewModel, album: album)
                      }
                      .buttonStyle(.plain)
                    }
                  }
                  .padding(.horizontal, 8)
                } else {
                  ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                      ForEach(albums.prefix(10)) { album in
                        NavigationLink {
                          AlbumView(viewModel: albumViewModel)
                            .environmentObject(downloadViewModel)
                            .onAppear { albumViewModel.setActiveAlbum(album: album) }
                        } label: { albumCard(album) }
                        .buttonStyle(.plain)
                      }
                    }
                    .padding(.horizontal, 16)
                  }
                }
              }
            }

            if (selectedScope == .all || selectedScope == .artists) && !artists.isEmpty {
              VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "Artistas")
                ScrollView(.horizontal, showsIndicators: false) {
                  LazyHStack(spacing: 14) {
                    ForEach(selectedScope == .artists ? artists : Array(artists.prefix(8))) { artist in
                      let artistImg = artist.mediumImageURL ?? artist.smallImageURL ?? artist.largeImageURL ?? ""
                      let cover = albumViewModel.getArtistCoverArt(id: artist.id, imageURL: artistImg)
                      NavigationLink {
                        ArtistDetailView(artist: artist)
                          .environmentObject(albumViewModel)
                          .environmentObject(downloadViewModel)
                      } label: {
                        VStack(spacing: 6) {
                          OrfeoArtworkView(
                            pathOrUrl: cover, size: 78, cornerRadius: 39, placeholderIcon: "music.mic"
                          )
                          Text(artist.name)
                            .customFont(.caption1)
                            .fontWeight(.bold)
                            .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                            .lineLimit(1)
                            .frame(width: 78)
                        }
                      }
                      .buttonStyle(.plain)
                    }
                  }
                  .padding(.horizontal, 16)
                }
              }
            }

            if (selectedScope == .all || selectedScope == .playlists) && !playlists.isEmpty {
              VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "Playlists")
                ScrollView(.horizontal, showsIndicators: false) {
                  LazyHStack(spacing: 12) {
                    ForEach(selectedScope == .playlists ? playlists : Array(playlists.prefix(8))) { playlist in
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
                            size: 126,
                            cornerRadius: 10,
                            placeholderIcon: "music.note.list"
                          )
                          Text(playlist.name)
                            .customFont(.caption1)
                            .fontWeight(.bold)
                            .foregroundColor(Color(red: 0.96, green: 0.94, blue: 0.89))
                            .lineLimit(1)
                            .frame(width: 126, alignment: .leading)
                          Text(playlist.ownerName)
                            .customFont(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .frame(width: 126, alignment: .leading)
                        }
                      }
                      .buttonStyle(.plain)
                    }
                  }
                  .padding(.horizontal, 16)
                }
              }
            }

            if (selectedScope == .all || selectedScope == .radios) && !radios.isEmpty {
              VStack(alignment: .leading, spacing: 10) {
                sectionHeader(title: "Radios")
                ScrollView(.horizontal, showsIndicators: false) {
                  LazyHStack(spacing: 12) {
                    ForEach(selectedScope == .radios ? radios : Array(radios.prefix(6)), id: \.id) { radio in
                      VStack(spacing: 6) {
                        ZStack {
                          RoundedRectangle(cornerRadius: 10, style: .continuous).fill(surface)
                          Image(systemName: "dot.radiowaves.left.and.right")
                            .font(.system(size: 26))
                            .foregroundColor(accent)
                        }
                        .frame(width: 104, height: 104)
                        Text(radio.name)
                          .customFont(.caption1)
                          .lineLimit(1)
                          .frame(width: 104)
                      }
                      .onTapGesture {
                        OrfeoHaptics.light()
                        playerViewModel.playRadioItem(radio: radio)
                      }
                    }
                  }
                  .padding(.horizontal, 16)
                }
              }
            }

            if isLoggedIn && NetworkMonitor.shared.isServerReachable && !debouncedQuery.isEmpty {
              Button {
                recordQueryInHistory()
                albumViewModel.requestServerDownload(query: debouncedQuery)
              } label: {
                HStack(spacing: 10) {
                  Image(systemName: "icloud.and.arrow.down.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(accent)
                  VStack(alignment: .leading, spacing: 2) {
                    Text("¿No está la versión que buscas?")
                      .font(.caption.weight(.bold))
                      .foregroundColor(.white)
                    Text("Descargar \"\(debouncedQuery)\" a Odiseo en FLAC")
                      .font(.caption2)
                      .foregroundColor(.white.opacity(0.65))
                      .lineLimit(1)
                  }
                  Spacer()
                  Image(systemName: "arrow.down.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(accent)
                }
                .padding(14)
                .background(surface)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                  RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(accent.opacity(0.32), lineWidth: 1)
                )
              }
              .buttonStyle(.plain)
              .padding(.horizontal, 16)
              .padding(.top, 6)
            }
          }
        }
        .padding(.top, 10)
        .playerBottomPadding(active: 95, inactive: 16)
      }
    }
    .background(OrfeoTheme.backgroundColor(for: backgroundStyle).ignoresSafeArea())
    .catalystAwareSearch(text: $searchText, prompt: "Canciones, álbumes, artistas...")
    .catalystAwareNavigationTitle("Buscar")
    .navigationDestination(for: Genre.self) { genre in
      GenreAlbumsView(genre: genre)
        .environmentObject(albumViewModel)
        .environmentObject(downloadViewModel)
    }
    .onAppear {
      if albumViewModel.artists.isEmpty { albumViewModel.getArtists() }
      if albumViewModel.songs.isEmpty { albumViewModel.fetchAllSongs() }
      if albumViewModel.playlists.isEmpty { albumViewModel.getPlaylists() }
      if albumViewModel.recentlyPlayedAlbums.isEmpty { albumViewModel.fetchRecentlyPlayedAlbums() }
      if albumViewModel.recentlyAddedAlbums.isEmpty { albumViewModel.fetchRecentlyAddedAlbums() }
      if radiosViewModel.radios.isEmpty { radiosViewModel.fetchAllRadios() }
      if albumViewModel.downloadedAlbums.isEmpty { albumViewModel.fetchDownloadedAlbums() }
      DispatchQueue.global(qos: .userInitiated).async {
        let cached = StreamCacheManager.shared.getCachedSongs()
        let downloaded = AlbumService.shared.getAllDownloadedSongs()
        let merged = Array(Set(cached + downloaded))
        DispatchQueue.main.async {
          offlineSongs = merged
        }
      }
      fetchGenres()
      if ProcessInfo.processInfo.arguments.contains("-UITestPushGenre") {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
          path.append(Genre(name: "Rock"))
        }
      }
    }
    .onChange(of: searchText) { newText in
      scheduleQueryUpdate(newText)
    }
  }

  var body: some View {
    if wrapInNavigationStack {
      NavigationStack(path: $path) {
        searchContentView
      }
    } else {
      searchContentView
    }
  }
}

struct OrfeoLaunchView: View {
  let statusText: String

  var body: some View {
    ZStack {
      Color.black.ignoresSafeArea()

      Image("OrfeoHero")
        .resizable()
        .scaledToFill()
        .ignoresSafeArea()
        .overlay(
          LinearGradient(
            colors: [
              Color.black.opacity(0.35),
              Color.black.opacity(0.55),
              Color.black.opacity(0.92),
            ],
            startPoint: .top,
            endPoint: .bottom
          )
          .ignoresSafeArea()
        )

      VStack(spacing: 16) {
        Spacer()

        Text("ORFEO")
          .font(.system(size: 42, weight: .bold, design: .serif))
          .tracking(10)
          .foregroundStyle(
            LinearGradient(
              colors: [Color(red: 0.98, green: 0.89, blue: 0.68), Color(red: 0.84, green: 0.66, blue: 0.35)],
              startPoint: .top,
              endPoint: .bottom
            )
          )
          .shadow(color: .black.opacity(0.8), radius: 12, x: 0, y: 4)

        ProgressView()
          .progressViewStyle(CircularProgressViewStyle(tint: Color(red: 0.94, green: 0.80, blue: 0.52)))
          .scaleEffect(1.05)

        Text(statusText)
          .font(.system(size: 13, weight: .medium))
          .foregroundColor(Color.white.opacity(0.82))
          .padding(.bottom, 54)
      }
      .padding(.horizontal, 28)
    }
  }
}

struct ContentView_Previews: PreviewProvider {
  static var previews: some View {
    ContentView()
  }
}
