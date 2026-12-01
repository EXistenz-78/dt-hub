import AppKit
import HubCore
import HubKit
import SwiftUI

/// Pictures of one colour, between the Canvas and the Moodboard: the colour picker, then a button that makes it the
/// start image (as large as the canvas) and one that adds a square of it to the Moodboard.
struct SolidColorRow: View {
  let generation: GenerationController
  let report: (ControlMessage) -> Void
  @State private var color = Color.white

  /// The side of the square added to the Moodboard.
  private static let moodboardSide = 128

  private var control: ControlStore { generation.control }

  var body: some View {
    HStack(spacing: DS.controlGap) {
      ColorPicker(String(localized: "control.color.pick"), selection: $color, supportsOpacity: false)
        .labelsHidden()
        .frame(width: 44)
        .help(String(localized: "control.color.pick"))
      DSIconButton(String(localized: "control.color.canvas"), systemImage: "arrow.up.square.fill", tint: .white) {
        let (width, height) = (generation.parameters.width, generation.parameters.height)
        add(width: width, height: height) { picture, name throws(ControlError) in
          try await control.setImage(picture, name: name, source: .color)
        }
      }
      DSIconButton(String(localized: "control.color.moodboard"), systemImage: "arrow.down.square.fill", tint: .white) {
        add(width: Self.moodboardSide, height: Self.moodboardSide) { picture, name throws(ControlError) in
          try await control.addMoodboardImage(picture, name: name, source: .color)
        }
      }
    }
  }

  /// Makes the picture of the chosen colour and hands it to `take`; what goes wrong is reported.
  private func add(
    width: Int, height: Int, take: @escaping @MainActor (CGImage, String) async throws(ControlError) -> Void
  ) {
    let converted = NSColor(color).usingColorSpace(.sRGB) ?? .white
    func byte(_ value: CGFloat) -> UInt8 { UInt8(min(255, max(0, (value * 255).rounded()))) }
    guard
      let picture = SolidColorImage.make(
        width: width, height: height, red: byte(converted.redComponent), green: byte(converted.greenComponent),
        blue: byte(converted.blueComponent))
    else { return }
    Task {
      do throws(ControlError) {
        try await take(picture, String(localized: "control.color.name"))
      } catch {
        report(.error(ControlText.error(error)))
      }
    }
  }
}
