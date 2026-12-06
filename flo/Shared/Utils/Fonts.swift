//
//  Fonts.swift
//  flo
//
//  Created by rizaldy on 06/06/24.
//

import Combine
import Foundation
import SwiftUI

enum TextStyle {
  case largeTitle
  case title
  case title1
  case title2
  case title3
  case headline
  case subheadline
  case body
  case callout
  case footnote
  case caption1
  case caption2
}

/// Shared font-scale cache so scrolling 1,200+ rows does not attach an
/// individual `@AppStorage` observer to every single `Text` leaf.
final class FontScaleStore: ObservableObject {
  static let shared = FontScaleStore()

  @Published private(set) var scale: CGFloat

  private init() {
    let raw = UserDefaults.standard.object(forKey: UserDefaultsKeys.uiFontScale) as? Double ?? 1.0
    self.scale = CGFloat(min(max(raw, 0.8), 1.4))
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(defaultsDidChange),
      name: UserDefaults.didChangeNotification,
      object: nil
    )
  }

  @objc private func defaultsDidChange() {
    let raw = UserDefaults.standard.object(forKey: UserDefaultsKeys.uiFontScale) as? Double ?? 1.0
    let clamped = CGFloat(min(max(raw, 0.8), 1.4))
    if abs(clamped - scale) > 0.001 {
      DispatchQueue.main.async {
        if abs(clamped - self.scale) > 0.001 {
          self.scale = clamped
        }
      }
    }
  }
}

struct CustomFont: ViewModifier {
  var textStyle: TextStyle
  @ObservedObject private var scaleStore = FontScaleStore.shared

  func body(content: Content) -> some View {
    let scale = scaleStore.scale
    let font: Font

    switch textStyle {
    case .largeTitle:
      font = .custom("Plus Jakarta Sans", size: 34 * scale)
    case .title:
      font = .custom("Plus Jakarta Sans", size: 28 * scale)
    case .title1:
      font = .custom("Plus Jakarta Sans", size: 28 * scale)
    case .title2:
      font = .custom("Plus Jakarta Sans", size: 22 * scale)
    case .title3:
      font = .custom("Plus Jakarta Sans", size: 20 * scale)
    case .headline:
      font = .custom("Plus Jakarta Sans", size: 17 * scale).weight(.bold)
    case .body:
      font = .custom("Plus Jakarta Sans", size: 17 * scale)
    case .callout:
      font = .custom("Plus Jakarta Sans", size: 16 * scale)
    case .subheadline:
      font = .custom("Plus Jakarta Sans", size: 15 * scale)
    case .footnote:
      font = .custom("Plus Jakarta Sans", size: 13 * scale)
    case .caption1:
      font = .custom("Plus Jakarta Sans", size: 12 * scale)
    case .caption2:
      font = .custom("Plus Jakarta Sans", size: 11 * scale)
    }

    return content.font(font)
  }
}

extension View {
  func customFont(_ textStyle: TextStyle) -> some View {
    self.modifier(CustomFont(textStyle: textStyle)).foregroundColor(.accent)
  }
}
