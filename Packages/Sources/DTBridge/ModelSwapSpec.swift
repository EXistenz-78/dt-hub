import Foundation
import HubKit

/// A model's specification with another text encoder or VAE. The server uses the specification that comes with a
/// request instead of its own, for that request only: no restart, and `custom.json` is never written.
enum ModelSwapSpec {
  /// `spec` with the files of `swap` instead of its own; `spec` itself without a swap; nil when it cannot be read.
  static func applying(_ swap: ModelSwap?, to spec: Data) -> Data? {
    guard let swap, !swap.isEmpty else { return spec }
    guard var object = (try? JSONSerialization.jsonObject(with: spec)) as? [String: Any] else { return nil }
    if let file = swap.textEncoder { object["text_encoder"] = file }
    if let file = swap.autoencoder { object["autoencoder"] = file }
    return try? JSONSerialization.data(withJSONObject: object)
  }
}

/// The specifications as they were before a swap replaced them in the client, which keeps what is registered: every
/// later job of the model registers the effective one again, and the catalog keeps reading the original.
struct ModelSpecOriginals {
  private var originals: [String: Data] = [:]

  /// The original of a model that was replaced at least once; nil for any other.
  func spec(for model: String) -> Data? { originals[model] }

  /// The specification to register for a job of `model` (`current` is what the client answers now); nil when nothing
  /// has to be registered.
  mutating func toRegister(_ model: String, current: Data?, swap: ModelSwap?) -> Data? {
    let replaces = swap.map { !$0.isEmpty } ?? false
    if originals[model] == nil {
      guard replaces, let current else { return nil }
      originals[model] = current
    }
    return originals[model].flatMap { ModelSwapSpec.applying(swap, to: $0) }
  }
}
