import Foundation
import HubKit

/// Kandinsky ImageSR 2.0 (spec 2026-12-02-kandinsky-imagesr): the model reads only a baked set of 26 noise levels `t`, one table
/// per scale factor. DT Hub shows a single "Creativity" 0…8 and picks the table from how much the start image was enlarged.
public enum KandinskySR {
  /// The DT Hub family (the engine's `version`).
  public static let family = "kandinsky_sr"
  /// The default Creativity (index 4 of each table); the Advanced field's own default.
  public static let defaultCreativity = AdvancedParameters.default.creativity
  /// Creativity runs from 0 to this value.
  public static let maxCreativity = AdvancedParameters.creativityRange.upperBound

  /// The scale factors that have their own table.
  public enum Factor: Int, CaseIterable, Sendable {
    case x1 = 1
    case x2 = 2
    case x4 = 4
  }

  private static let tables: [Factor: [Double]] = [
    .x1: [0.005, 0.015, 0.025, 0.035, 0.05, 0.07, 0.086, 0.10, 0.118],
    .x2: [0.07, 0.086, 0.118, 0.134, 0.15, 0.18, 0.21, 0.27, 0.30],
    .x4: [0.17, 0.1885, 0.207, 0.2255, 0.244, 0.278, 0.312, 0.346, 0.38],
  ]

  /// The `t` (the request's `strength`) for a Creativity and a factor. Creativity is clamped to 0…8.
  public static func timestep(creativity: Int, factor: Factor) -> Double {
    let table = tables[factor] ?? []
    return table[min(max(creativity, 0), maxCreativity)]
  }

  /// The factor for a start image used at `sourceWidth × sourceHeight` and enlarged to the target: the larger of the two
  /// ratios, rounded to the nearest of 1, 2, 4 on a log scale. Non-positive sizes give ×1.
  public static func factor(
    sourceWidth: Double, sourceHeight: Double, targetWidth: Int, targetHeight: Int
  ) -> Factor {
    guard sourceWidth > 0, sourceHeight > 0, targetWidth > 0, targetHeight > 0 else { return .x1 }
    let ratio = max(Double(targetWidth) / sourceWidth, Double(targetHeight) / sourceHeight)
    guard ratio.isFinite, ratio > 0 else { return .x1 }
    let logRatio = log2(ratio)
    return Factor.allCases.min {
      abs(log2(Double($0.rawValue)) - logRatio) < abs(log2(Double($1.rawValue)) - logRatio)
    } ?? .x1
  }

  /// The factor from the part of the start image the Control tab's framing uses. Without a window (no start image, or a plug-in
  /// that sends an already enlarged tile) it is ×1.
  public static func factor(window: PluginImageWindow?, targetWidth: Int, targetHeight: Int) -> Factor {
    guard let window else { return .x1 }
    return factor(
      sourceWidth: window.width, sourceHeight: window.height, targetWidth: targetWidth, targetHeight: targetHeight)
  }

  /// The `t` a RUN sends as the start image's strength, and the factor it comes from: the Creativity looked up in the
  /// table of the factor between the framed part of the start image (`window`, nil when unknown: ×1) and the canvas.
  public static func strength(
    creativity: Int, window: PluginImageWindow?, targetWidth: Int, targetHeight: Int
  ) -> (t: Double, factor: Factor) {
    let scale = factor(window: window, targetWidth: targetWidth, targetHeight: targetHeight)
    return (timestep(creativity: creativity, factor: scale), scale)
  }
}
