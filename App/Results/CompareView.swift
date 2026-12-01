import HubCore
import HubKit
import SwiftUI

/// The two pictures selected in the strip, one over the other: the older ("A") left of the divider, the newer ("B")
/// right of it. The wheel, the pinch and a drag move both together; a double click goes back to the fitted view.
/// The caller gives it an `id` per pair, so a new pair starts fitted, with the divider in the middle.
struct CompareView: View {
  let before: GeneratedImage
  let after: GeneratedImage

  /// The whole pictures, once read from their files; until then the reduced ones of the strip.
  @State private var full: (before: CGImage, after: CGImage)?
  @State private var zoom = ResultZoom()
  /// Where the divider is, as a share of the width.
  @State private var divider: CGFloat = 0.5
  @State private var dragLast: CGSize = .zero
  @State private var pinchLast: CGFloat = 1

  private static let space = "compare"
  /// The width around the line that takes the pointer.
  private static let grip: CGFloat = 28

  var body: some View {
    GeometryReader { geo in
      let area = CGSize(width: max(geo.size.width - 12, 1), height: max(geo.size.height - 12, 1))
      let first = full?.before ?? before.image
      let second = full?.after ?? after.image
      let bounds = ResultCompare.panBounds(fitted(first, in: area), fitted(second, in: area))
      let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
      let cut = geo.size.width * divider
      ZStack {
        // Each picture is cut after the zoom, so that with different shapes neither shows behind the other.
        layer(first, size: geo.size)
          .mask(alignment: .leading) { Rectangle().frame(width: cut) }
        layer(second, size: geo.size)
          .mask(alignment: .trailing) { Rectangle().frame(width: geo.size.width - cut) }
      }
      .frame(width: geo.size.width, height: geo.size.height)
      .contentShape(Rectangle())
      .clipped()
      .background(
        ZoomEventMonitor(isActive: true) { anchor, factor in
          zoom.zoom(by: factor, at: anchor, view: area, fitted: bounds)
        }
      )
      .onTapGesture(count: 2) { zoom.reset() }
      .gesture(
        DragGesture(minimumDistance: 2)
          .onChanged { value in
            guard zoom.isZoomed else { return }
            let step = CGSize(
              width: value.translation.width - dragLast.width, height: value.translation.height - dragLast.height)
            dragLast = value.translation
            zoom.pan(by: step, view: area, fitted: bounds)
          }
          .onEnded { _ in dragLast = .zero }
      )
      .gesture(
        MagnifyGesture()
          .onChanged { value in
            let anchor = CGPoint(x: value.startLocation.x - center.x, y: value.startLocation.y - center.y)
            zoom.zoom(by: value.magnification / pinchLast, at: anchor, view: area, fitted: bounds)
            pinchLast = value.magnification
          }
          .onEnded { _ in pinchLast = 1 }
      )
      .overlay(alignment: .bottomLeading) { CompareLetter(text: "A").padding(10) }
      .overlay(alignment: .bottomTrailing) { CompareLetter(text: "B").padding(10) }
      .overlay { handle(width: geo.size.width, height: geo.size.height) }
      .coordinateSpace(.named(Self.space))
    }
    .task {
      let (older, newer) = (before, after)
      let read = await Task.detached(priority: .userInitiated) {
        (ResultCompare.fullImage(of: older), ResultCompare.fullImage(of: newer))
      }.value
      guard !Task.isCancelled else { return }
      full = (before: read.0, after: read.1)
    }
  }

  private func fitted(_ image: CGImage, in view: CGSize) -> CGSize {
    let w = CGFloat(image.width), h = CGFloat(image.height)
    guard w > 0, h > 0 else { return .zero }
    let scale = min(view.width / w, view.height / h)
    return CGSize(width: w * scale, height: h * scale)
  }

  private func layer(_ image: CGImage, size: CGSize) -> some View {
    Image(decorative: image, scale: 1)
      .resizable()
      .interpolation(.high)
      .scaledToFit()
      .padding(6)
      .scaleEffect(zoom.scale)
      .offset(x: zoom.offset.x, y: zoom.offset.y)
      .frame(width: size.width, height: size.height)
  }

  /// The line and its round grip; a drag on them moves the divider, not the pictures.
  private func handle(width: CGFloat, height: CGFloat) -> some View {
    ZStack {
      Rectangle().fill(Color.white).frame(width: 2).shadow(color: .black.opacity(0.5), radius: 2)
      Image(systemName: "chevron.left.chevron.right")
        .font(.system(size: 13, weight: .bold))
        .frame(width: 34, height: 34)
        .dsGlass(Circle())
    }
    .frame(width: Self.grip, height: height)
    .contentShape(Rectangle())
    .pointerStyle(.columnResize)
    .highPriorityGesture(
      DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
        .onChanged { divider = ResultCompare.divider(x: $0.location.x, width: width) }
    )
    .position(x: width * divider, y: height / 2)
    .accessibilityElement()
    .accessibilityLabel(String(localized: "results.compare.handle"))
    .accessibilityValue(Text(divider, format: .percent.precision(.fractionLength(0))))
    .accessibilityAdjustableAction { direction in
      let step: CGFloat = direction == .increment ? 0.1 : -0.1
      divider = ResultCompare.divider(x: (divider + step) * width, width: width)
    }
  }
}

/// The "A" or "B" of a compared picture, over the large view and over its thumbnail in the strip.
struct CompareLetter: View {
  let text: String

  var body: some View {
    Text(verbatim: text)
      .font(.system(size: 12, weight: .bold, design: .rounded))
      .foregroundStyle(.white)
      .frame(minWidth: 22, minHeight: 22)
      .background(Circle().fill(Color.black.opacity(0.65)))
      .allowsHitTesting(false)
  }
}
