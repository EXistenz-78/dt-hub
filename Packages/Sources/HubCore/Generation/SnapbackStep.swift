import CoreGraphics
import Foundation
import HubKit
import ImageIO

/// What is done to each picture of an edit before it is saved: with Ideogram 4.6, `Snapback` against the canvas
/// or, without one, the first Moodboard picture.
public enum SnapbackStep {
  public static let family = "ideogram_4.6"

  /// Whether the switch has a meaning for this model: Ideogram 4.6 with a model that edits.
  public static func applies(family: String?, editModel: Bool) -> Bool {
    family == Self.family && editModel
  }

  /// Nil when there is nothing to do: switched off, another family, a model that does not edit, or no pictures.
  public static func make(
    enabled: Bool, family: String?, editModel: Bool, inputs: GenerationInputs
  ) -> (@Sendable (CGImage) -> CGImage)? {
    guard enabled, applies(family: family, editModel: editModel) else { return nil }
    let canvas = inputs.image
    let picture = inputs.hints.first { $0.weight > 0 }?.imageData
    // What was to be regenerated, and the margins whatever fills them, count as changed.
    let mask = canvas == nil ? nil : inputs.margins ?? inputs.mask
    guard canvas != nil || picture != nil else { return nil }
    return { result in
      let reference = canvas ?? picture.flatMap { data in
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
      }
      guard let reference else { return result }
      return Snapback.apply(output: result, reference: reference, mask: mask) ?? result
    }
  }
}
