import Foundation
import HubKit
import Testing

@testable import DTBridge

struct ModelSwapSpecTests {
  let original = Data(#"{"file":"m.ckpt","name":"M","text_encoder":"te.ckpt","autoencoder":"vae.ckpt","default_scale":16}"#.utf8)

  private func object(_ data: Data?) -> [String: Any] {
    (data.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any] ?? [:]
  }

  @Test func onlyTheChosenFilesChange() {
    let swapped = object(ModelSwapSpec.applying(ModelSwap(textEncoder: "te_i8x.ckpt"), to: original))
    #expect(swapped["text_encoder"] as? String == "te_i8x.ckpt" && swapped["autoencoder"] as? String == "vae.ckpt")
    #expect(swapped["default_scale"] as? Int == 16 && swapped["file"] as? String == "m.ckpt")
    let vae = object(ModelSwapSpec.applying(ModelSwap(autoencoder: "v2.ckpt"), to: original))
    #expect(vae["autoencoder"] as? String == "v2.ckpt" && vae["text_encoder"] as? String == "te.ckpt")
    #expect(ModelSwapSpec.applying(nil, to: original) == original)
    #expect(ModelSwapSpec.applying(ModelSwap(autoencoder: "v2.ckpt"), to: Data("x".utf8)) == nil)
  }

  /// The client keeps what is registered: going back must register the original again.
  @Test func goingBackRegistersTheOriginalAgain() {
    var originals = ModelSpecOriginals()
    #expect(originals.toRegister("m.ckpt", current: original, swap: nil) == nil, "nothing was ever replaced")
    let first = originals.toRegister("m.ckpt", current: original, swap: ModelSwap(textEncoder: "te_i8x.ckpt"))
    #expect(object(first)["text_encoder"] as? String == "te_i8x.ckpt")
    // The client now answers with the replaced one.
    #expect(originals.spec(for: "m.ckpt") == original)
    let back = originals.toRegister("m.ckpt", current: first, swap: nil)
    #expect(back == original)
    let second = originals.toRegister("m.ckpt", current: first, swap: ModelSwap(autoencoder: "v2.ckpt"))
    #expect(object(second)["text_encoder"] as? String == "te.ckpt" && object(second)["autoencoder"] as? String == "v2.ckpt")
    #expect(originals.toRegister("unknown.ckpt", current: nil, swap: ModelSwap(autoencoder: "v2.ckpt")) == nil)
  }
}
