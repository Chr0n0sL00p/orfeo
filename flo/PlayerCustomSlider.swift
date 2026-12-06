//
//  CustomSlider.swift
//  flo
//
//  Created by rizaldy on 05/06/24.
//

import SwiftUI

struct PlayerCustomSlider: View {
  var isMediaLoading: Bool = false

  @Binding var isSeeking: Bool
  @Binding var value: Double
  var accentColor: Color = .white
  var onSeekingProgressChanged: ((Double?) -> Void)? = nil

  @State private var tempValue: Double = 0.0

  var range: ClosedRange<Double>
  var onEnded: (Double) -> Void

  var body: some View {
    GeometryReader { geometry in
      let span = self.range.upperBound - self.range.lowerBound
      let displayVal = isSeeking ? tempValue : value
      let clamped = min(max(displayVal, range.lowerBound), range.upperBound)
      let normalized: CGFloat = {
        guard span.isFinite, span != 0 else { return 0 }
        let v = (clamped - range.lowerBound) / span
        guard v.isFinite else { return 0 }
        return CGFloat(min(max(v, 0), 1))
      }()
      let safeWidth: CGFloat = (geometry.size.width.isFinite && geometry.size.width > 0) ? geometry.size.width : 0
      let trackHeight: CGFloat = isSeeking ? 7 : 4.5

      ZStack(alignment: .leading) {
        Capsule()
          .fill(Color.white.opacity(0.22))
          .frame(height: trackHeight)

        Capsule()
          .fill(isSeeking ? accentColor : Color.white)
          .frame(width: max(0, normalized * safeWidth), height: trackHeight)
          .opacity(isMediaLoading ? 0.25 : 1)

        Circle()
          .fill(Color.white)
          .frame(width: isSeeking ? 15 : 10, height: isSeeking ? 15 : 10)
          .shadow(color: .black.opacity(0.35), radius: 4, x: 0, y: 1)
          .offset(x: max(0, min(safeWidth - (isSeeking ? 15 : 10), normalized * safeWidth - (isSeeking ? 7.5 : 5))))
          .opacity(isMediaLoading ? 0 : (isSeeking ? 1 : 0.9))
      }
      .frame(height: 28)
      .contentShape(Rectangle())
      .animation(.easeOut(duration: 0.14), value: isSeeking)
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { gesture in
            if !self.isSeeking {
              OrfeoHaptics.light()
            }
            self.isSeeking = true
            guard safeWidth > 0 else { return }
            let raw = Double(gesture.location.x / safeWidth)
            guard raw.isFinite else { return }
            let newValue = self.range.lowerBound + raw * span
            let clamped = min(max(newValue, self.range.lowerBound), self.range.upperBound)
            guard clamped.isFinite else { return }
            self.tempValue = clamped
            onSeekingProgressChanged?(clamped)
          }
          .onEnded { gesture in
            guard safeWidth > 0 else {
              self.isSeeking = false
              onSeekingProgressChanged?(nil)
              return
            }
            let raw = Double(gesture.location.x / safeWidth)
            guard raw.isFinite else {
              self.isSeeking = false
              onSeekingProgressChanged?(nil)
              return
            }
            var newValue = self.range.lowerBound + raw * span
            newValue = min(max(newValue, self.range.lowerBound), self.range.upperBound)
            guard newValue.isFinite else {
              self.isSeeking = false
              onSeekingProgressChanged?(nil)
              return
            }
            self.value = newValue
            self.isSeeking = false
            onSeekingProgressChanged?(nil)
            OrfeoHaptics.selection()
            onEnded(newValue)
          }
      )
    }
    .frame(height: 28)
  }
}

struct CustomSliders_Previews: PreviewProvider {
  static var previews: some View {
    PreviewWrapper()
  }

  struct PreviewWrapper: View {
    @State private var value: Double = 0.30
    @State private var isSeeking: Bool = false

    var body: some View {
      ZStack {
        Color.black
        HStack {
          PlayerCustomSlider(isSeeking: $isSeeking, value: $value, range: 0...1) { value in
            self.value = value
          }
        }.padding()
      }.ignoresSafeArea()
    }
  }
}
