import AppKit
import HubCore
import HubKit
import SwiftUI

/// The button of a card that makes a picture of one colour: a popover with the colour picker and "Add".
struct SolidColorButton: View {
  /// The tooltip and the title of the popover.
  let title: String
  /// "256 × 256 px": the size of the picture that will be made.
  let width: Int
  let height: Int
  let add: (CGImage) -> Void
  @State private var isOpen = false
  @State private var color = Color.white

  var body: some View {
    Button {
      isOpen = true
    } label: {
      Image(systemName: "paintpalette").font(.system(size: 13, weight: .semibold))
    }
    .buttonStyle(.plain)
    .foregroundStyle(.secondary)
    .help(title)
    .accessibilityLabel(title)
    .popover(isPresented: $isOpen, arrowEdge: .bottom) {
      VStack(alignment: .leading, spacing: DS.rowGap) {
        Text(verbatim: title).font(.headline)
        ColorPicker("control.color.pick", selection: $color, supportsOpacity: false)
        Text(verbatim: "\(width) × \(height) px").font(.caption).foregroundStyle(.secondary).monospacedDigit()
        Button("control.color.add") {
          let converted = NSColor(color).usingColorSpace(.sRGB) ?? .white
          func byte(_ value: CGFloat) -> UInt8 { UInt8(min(255, max(0, (value * 255).rounded()))) }
          if let image = SolidColorImage.make(
            width: width, height: height, red: byte(converted.redComponent), green: byte(converted.greenComponent),
            blue: byte(converted.blueComponent))
          {
            add(image)
          }
          isOpen = false
        }
        .buttonStyle(DSPillButtonStyle(prominent: true))
      }
      .padding(DS.panelPadding)
      .frame(minWidth: 220)
    }
  }
}
