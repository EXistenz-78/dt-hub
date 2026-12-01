import Foundation
import HubKit

/// Name, family and capabilities of a model file, read from its Draw Things model specification.
struct ModelSpecInfo: Equatable, Sendable {
  let name: String
  let family: String?
  var capabilities: ModelCapabilities = .unknown
  var details: ModelDetails = .unknown
}

/// Turns what the server's echo reports into a `ModelCatalog` (spec §5).
///
/// A file is a model when a model specification describes it: the specs bundled with
/// DrawThings-Swift cover the official models, the server's own cover the imported ones.
/// Every other file (text encoders, VAEs, ControlNets, upscalers…) is not a model.
/// LoRAs come from the server's LoRA metadata; a file named `…_lora_…` without metadata
/// is still listed, with no family.
enum CatalogBuilder {
  static func build(files: [String], modelSpecs: [String: ModelSpecInfo], loraMetadata: Data) -> ModelCatalog {
    let installed = Set(files)
    let loraEntries = parseLoRAMetadata(loraMetadata).filter { installed.contains($0.file) }
    let loraFiles = Set(loraEntries.map(\.file))

    let models = files
      .filter { !loraFiles.contains($0) }
      .compactMap { file in
        modelSpecs[file].map {
          CatalogModel(
            file: file, name: $0.name, family: $0.family, capabilities: $0.capabilities, details: $0.details)
        }
      }
    let others = files.filter { !loraFiles.contains($0) && modelSpecs[$0] == nil }
    let unlistedLoRAs = files
      .filter { $0.contains("_lora_") && !loraFiles.contains($0) && modelSpecs[$0] == nil }
      .map { CatalogLoRA(file: $0, name: $0, family: nil) }

    return ModelCatalog(
      models: models, loras: loraEntries + unlistedLoRAs, fileCount: files.count,
      upscalers: others.filter(isUpscaler).sorted(), faceRestorers: others.filter(isFaceRestorer).sorted(), files: files)
  }

  /// The catalog with the models of Draw Things' lists (Official, Community, Uncurated) that are not in the server's folder,
  /// marked as remote: with DT+ (Bridge Mode) the cloud runs them. Nothing else changes.
  static func addingRemoteModels(
    to catalog: ModelCatalog, live: [String: Data], sources: [String: ModelSource] = [:]
  ) -> ModelCatalog {
    let installed = Set(catalog.models.map(\.file))
    let remote = live.keys.sorted().filter { !installed.contains($0) }.compactMap { file -> CatalogModel? in
      guard let json = live[file] else { return nil }
      let info = specInfo(json: json, file: file)
      return CatalogModel(
        file: file, name: info.name, family: info.family, capabilities: info.capabilities, isRemote: true,
        source: sources[file], details: info.details)
    }
    guard !remote.isEmpty || !sources.isEmpty else { return catalog }
    // The installed models that are in a list say so too.
    let local = catalog.models.map { model in
      sources[model.file].map { model.with(source: $0, isRemote: model.isRemote) } ?? model
    }
    return ModelCatalog(
      models: local + remote, loras: catalog.loras, fileCount: catalog.fileCount, upscalers: catalog.upscalers,
      faceRestorers: catalog.faceRestorers, files: catalog.files)
  }

  /// The list a file comes from: Official, then Community, then Uncurated (the first one that has it).
  /// `bundled` files (the video specs shipped with the app) that no list has count as Community.
  static func sources(
    official: [String: Data], community: [String: Data], uncurated: [String: Data], bundled: Set<String> = []
  ) -> [String: ModelSource] {
    var result: [String: ModelSource] = [:]
    for file in bundled { result[file] = .community }
    for file in uncurated.keys { result[file] = .uncurated }
    for file in community.keys { result[file] = .community }
    for file in official.keys { result[file] = .official }
    return result
  }

  /// The catalog while DT+ is on and the cloud's list is known: the models are only those the cloud has (the installed
  /// ones keep the server's description, the others come from `specs` and are marked as remote), minus a deprecated
  /// Official model that is not installed. Each model carries the list it comes from (`sources`); an installed one that
  /// no list has stays in the catalog with no source: the picker does not show it (spec §2) but, if it is the chosen
  /// one, RUN still finds it. The
  /// LoRAs are the local ones plus the cloud's (`cloudLoRAs`, from Draw Things' `loras.json`, or by name when it does
  /// not list them). The LoRA card keeps showing only the family of the current model.
  static func cloudCatalog(
    local: ModelCatalog, specs: [String: Data], sources: [String: ModelSource], deprecated: Set<String>,
    cloudFiles: Set<String>, cloudLoRAs: [CatalogLoRA]
  ) -> ModelCatalog {
    let localModels = local.models.compactMap { model -> CatalogModel? in
      if cloudFiles.contains(model.file) { return model.with(source: sources[model.file], isRemote: false) }
      // An installed video model the cloud does not list stays: the server can run it.
      guard VideoFamilies.isEnabled(model.family) else { return nil }
      return CatalogModel(
        file: model.file, name: model.name, family: model.family, capabilities: model.capabilities, isRemote: false,
        source: sources[model.file], isLocalOnly: true, details: model.details)
    }
    let localFiles = Set(local.models.map(\.file))
    let remote = specs.keys.sorted().filter {
      cloudFiles.contains($0) && !localFiles.contains($0) && !deprecated.contains($0)
    }.compactMap { file -> CatalogModel? in
      guard let json = specs[file] else { return nil }
      let info = specInfo(json: json, file: file)
      return CatalogModel(
        file: file, name: info.name, family: info.family, capabilities: info.capabilities, isRemote: true,
        source: sources[file], details: info.details)
    }

    var known = Set(local.loras.map(\.file))
    var loras = local.loras
    let described = Dictionary(cloudLoRAs.map { ($0.file, $0) }) { first, _ in first }
    for file in cloudFiles.sorted() where file.contains("_lora") && !known.contains(file) {
      known.insert(file)
      loras.append(described[file] ?? CatalogLoRA(file: file, name: file, family: inferredFamily(ofLoRA: file)))
    }
    return ModelCatalog(
      models: localModels + remote, loras: loras, fileCount: local.fileCount, upscalers: local.upscalers,
      faceRestorers: local.faceRestorers, files: local.files)
  }

  /// The family of a cloud LoRA that `loras.json` does not list (old speed-ups of SD 1.5, SDXL, SD3, LTX, Wan), from
  /// its file name; nil when the name does not say (it then shows for every model, as an unknown one).
  static func inferredFamily(ofLoRA file: String) -> String? {
    let name = file.lowercased()
    if name.contains("refiner") { return nil }
    if name.contains("sd3") { return "sd3" }
    if name.contains("ltx_2.3") { return "ltx2.3" }
    if name.contains("wan_2.1_14b") { return "wan_v2.1_14b" }
    if name.contains("wan_2.1_1.3b") { return "wan_v2.1_1.3b" }
    if name.contains("sdxl") || name.contains("_xl_") || name.contains("fooocus") { return "sdxl_base_v0.9" }
    if name.contains("sd_v1") || name.contains("v1.5") { return "v1" }
    return nil
  }

  /// Upscalers of Draw Things' zoo (Real-ESRGAN, UltraSharp, Remacri, NMKD…), by file name.
  static func isUpscaler(_ file: String) -> Bool {
    let name = file.lowercased()
    // Latent upscalers (e.g. LTX's spatial upscaler) are helpers of a model, not image upscalers.
    guard !name.contains("_lora_"), !name.contains("latent"), !name.contains("spatial") else { return false }
    return ["esrgan", "upscal", "ultrasharp", "remacri", "superscale", "4x_", "2x_"].contains { name.contains($0) }
  }

  /// Face restorers of Draw Things' zoo (RestoreFormer, CodeFormer, GFPGAN), by file name;
  /// ParseNet is their helper, not a choice.
  static func isFaceRestorer(_ file: String) -> Bool {
    let name = file.lowercased()
    return ["restoreformer", "codeformer", "gfpgan"].contains { name.contains($0) }
  }

  /// The server's LoRA metadata: a JSON array of objects with `file`, `name`, `version`,
  /// `prefix` (the trigger word) and, for some, `weight`.
  /// Unreadable data or entries without `file` are skipped, never fatal.
  static func parseLoRAMetadata(_ data: Data) -> [CatalogLoRA] {
    guard !data.isEmpty,
      let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]]
    else { return [] }
    return array.compactMap { entry in
      guard let file = entry["file"] as? String else { return nil }
      return CatalogLoRA(
        file: file, name: entry["name"] as? String ?? file, family: entry["version"] as? String,
        trigger: (entry["prefix"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
        defaultWeight: (entry["weight"] as? NSNumber)?.doubleValue)
    }
  }

  /// Name, family and capabilities from a spec's JSON object; the file name stands in for a
  /// missing name.
  static func specInfo(json: Data, file: String) -> ModelSpecInfo {
    let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] ?? [:]
    return ModelSpecInfo(
      name: object["name"] as? String ?? file, family: object["version"] as? String,
      capabilities: capabilities(object), details: details(object, file: file))
  }

  /// The files and the words about the model that the user is shown.
  static func details(_ spec: [String: Any], file: String) -> ModelDetails {
    func text(_ key: String) -> String? {
      (spec[key] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }
    var extra: [String] = []
    let others = [text("clip_encoder"), text("t5_encoder")].compactMap { $0 }
      + (spec["additional_clip_encoders"] as? [String] ?? [])
    for name in others where !name.isEmpty && name != file && !extra.contains(name) { extra.append(name) }
    return ModelDetails(
      textEncoder: text("text_encoder"), autoencoder: text("autoencoder"), extraEncoders: extra,
      nativeSize: (spec["default_scale"] as? Int).map { $0 * 64 },
      modifier: text("modifier").flatMap { $0 == "none" ? nil : $0 },
      pageURL: text("hugging_face_link").flatMap(page), author: text("copyright"), note: text("note"))
  }

  /// A model's page: a full `https` address, or a Hugging Face repository ("owner/name").
  private static func page(_ link: String) -> URL? {
    guard !link.contains(where: \.isWhitespace) else { return nil }
    if link.contains("://") { return link.hasPrefix("https://") ? URL(string: link) : nil }
    return link.split(separator: "/").count == 2 ? URL(string: "https://huggingface.co/\(link)") : nil
  }

  /// What the spec says the model supports: guidance embed, TeaCache coefficients, its text
  /// encoders (CLIP-L, OpenCLIP-G, T5) and its native size (`default_scale` × 64).
  static func capabilities(_ spec: [String: Any]) -> ModelCapabilities {
    let textEncoder = spec["text_encoder"] as? String ?? ""
    let encoders = [textEncoder, spec["clip_encoder"] as? String ?? "", spec["t5_encoder"] as? String ?? ""]
      + (spec["additional_clip_encoders"] as? [String] ?? [])
    func has(_ fragment: String) -> Bool { encoders.contains { $0.contains(fragment) } }
    return ModelCapabilities(
      guidanceEmbed: spec["guidance_embed"] as? Bool ?? false,
      teaCache: spec["tea_cache_coefficients"] != nil,
      clipL: has("clip_vit_l14"),
      openClipG: has("open_clip_vit_bigg14"),
      t5: has("t5_xxl"),
      optionalT5: spec["t5_encoder"] != nil,
      clipSkip: textEncoder.contains("clip_vit") || textEncoder.contains("open_clip"),
      nativeSize: (spec["default_scale"] as? Int).map { $0 * 64 },
      modifier: spec["modifier"] as? String,
      paddedTextEncodingLength: spec["padded_text_encoding_length"] as? Int ?? 0,
      isConsistencyModel: spec["is_consistency_model"] as? Bool ?? false,
      dualAttentionLayers: (spec["mmdit"] as? [String: Any])?["dual_attention_layers"] as? [Int] ?? [])
  }
}

extension VideoModelSpecs {
  /// The specs of the lists plus the bundled ones for the files the lists do not have (the lists win).
  static func filling(_ lists: [String: Data]) -> [String: Data] {
    byFile.reduce(into: lists) { result, entry in
      if result[entry.key] == nil { result[entry.key] = Data(entry.value.utf8) }
    }
  }
}
