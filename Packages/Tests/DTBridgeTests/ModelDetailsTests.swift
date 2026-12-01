import Foundation
import HubKit
import Testing

@testable import DTBridge

/// What the catalog keeps of each model's specification, and the files of the server.
struct ModelDetailsTests {
  private func info(_ object: [String: Any], file: String = "m.ckpt") -> ModelSpecInfo {
    CatalogBuilder.specInfo(json: try! JSONSerialization.data(withJSONObject: object), file: file)
  }

  @Test func theDetailsComeFromTheSpecification() {
    let details = info([
      "name": "M", "text_encoder": "te_q8p.ckpt", "autoencoder": "vae_f16.ckpt", "clip_encoder": "m.ckpt",
      "t5_encoder": "t5.ckpt", "additional_clip_encoders": ["g.ckpt", "t5.ckpt"], "default_scale": 16,
      "modifier": "kontext", "hugging_face_link": "krea/Krea-2-Turbo", "copyright": "© Someone", "note": "A **note**",
    ]).details
    #expect(details.textEncoder == "te_q8p.ckpt" && details.autoencoder == "vae_f16.ckpt")
    #expect(details.extraEncoders == ["t5.ckpt", "g.ckpt"], "no doubles, and not the model's own file")
    #expect(details.nativeSize == 1024 && details.modifier == "kontext" && details.author == "© Someone")
    #expect(details.pageURL?.absoluteString == "https://huggingface.co/krea/Krea-2-Turbo")
    #expect(details.note == "A **note**")
  }

  @Test func whatIsMissingOrEmptyIsNothing() {
    #expect(info(["name": "M"]).details == .unknown)
    #expect(
      info(["text_encoder": "", "autoencoder": "", "modifier": "none", "copyright": " ", "note": "", "hugging_face_link": ""])
        .details == .unknown)
  }

  @Test func onlyAnHttpsPageIsKept() {
    func page(_ link: String) -> String? { info(["hugging_face_link": link]).details.pageURL?.absoluteString }
    #expect(page("https://civitai.com/models/1") == "https://civitai.com/models/1")
    #expect(page("http://example.com/x") == nil)
    #expect(page("file:///etc/passwd") == nil)
    #expect(page("two words/here") == nil)
  }

  @Test func theCatalogKeepsTheDetailsAndTheServersFiles() throws {
    let files = [
      "m.ckpt", "te_q8p.ckpt", "te_q8p.ckpt-tensordata", "alt_vae_f16.ckpt", "x_lora_f16.ckpt",
      "4x_ultrasharp_f16.ckpt", "restoreformer_v1.0_f16.ckpt", "tok.json",
    ]
    let spec = info(["name": "M", "text_encoder": "te_q8p.ckpt"])
    let catalog = CatalogBuilder.build(files: files, modelSpecs: ["m.ckpt": spec], loraMetadata: Data())
    #expect(catalog.files == files)
    #expect(catalog.model(forFile: "m.ckpt")?.details.textEncoder == "te_q8p.ckpt")
    #expect(catalog.addableFiles == ["alt_vae_f16.ckpt", "te_q8p.ckpt"])
    let remote = CatalogBuilder.addingRemoteModels(
      to: catalog, live: ["r.ckpt": Data(#"{"name":"R","autoencoder":"v.ckpt"}"#.utf8)], sources: ["m.ckpt": .official])
    #expect(remote.files == files)
    #expect(remote.model(forFile: "m.ckpt")?.details.textEncoder == "te_q8p.ckpt")
    #expect(remote.model(forFile: "r.ckpt")?.details.autoencoder == "v.ckpt")
    let cloud = CatalogBuilder.cloudCatalog(
      local: catalog, specs: [:], sources: [:], deprecated: [], cloudFiles: ["m.ckpt"], cloudLoRAs: [])
    #expect(cloud.files == files && cloud.model(forFile: "m.ckpt")?.details.textEncoder == "te_q8p.ckpt")
  }
}
