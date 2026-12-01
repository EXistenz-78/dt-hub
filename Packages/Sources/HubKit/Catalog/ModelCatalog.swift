import Foundation

/// The files a model is made of, and what its specification says about it for the user. Nil is "not said".
public struct ModelDetails: Equatable, Sendable {
  public let textEncoder: String?
  public let autoencoder: String?
  /// The other text encoders (CLIP, T5), without the model's own file.
  public let extraEncoders: [String]
  /// The side the model was made for, in pixels.
  public let nativeSize: Int?
  /// "kontext", "kontext_kv"… for a model that edits pictures.
  public let modifier: String?
  public let pageURL: URL?
  /// Who made the model, or holds its rights.
  public let author: String?
  /// Markdown.
  public let note: String?

  public init(
    textEncoder: String? = nil, autoencoder: String? = nil, extraEncoders: [String] = [], nativeSize: Int? = nil,
    modifier: String? = nil, pageURL: URL? = nil, author: String? = nil, note: String? = nil
  ) {
    self.textEncoder = textEncoder
    self.autoencoder = autoencoder
    self.extraEncoders = extraEncoders
    self.nativeSize = nativeSize
    self.modifier = modifier
    self.pageURL = pageURL
    self.author = author
    self.note = note
  }

  public static let unknown = ModelDetails()
}

/// A generative model installed on the Draw Things server.
public struct CatalogModel: Identifiable, Equatable, Sendable {
  public var id: String { file }
  public let file: String
  public let name: String
  /// Draw Things model version, e.g. "flux2_9b": the model family key of spec §5.
  public let family: String?
  /// What the model supports, from its specification.
  public let capabilities: ModelCapabilities
  /// In Draw Things' lists but not in the server's folder: only DT+ (the cloud, through Bridge Mode) can run it.
  public let isRemote: Bool
  /// The Draw Things list the model comes from; nil outside DT+ (the menu does not group by it there).
  public let source: ModelSource?
  /// Installed on the server but not in the cloud's list: a video model the cloud does not have yet (DT+).
  public let isLocalOnly: Bool
  public let details: ModelDetails

  public init(
    file: String, name: String, family: String?, capabilities: ModelCapabilities = .unknown, isRemote: Bool = false,
    source: ModelSource? = nil, isLocalOnly: Bool = false, details: ModelDetails = .unknown
  ) {
    self.details = details
    self.isLocalOnly = isLocalOnly
    self.isRemote = isRemote
    self.source = source
    self.file = file
    self.name = name
    self.family = family
    self.capabilities = capabilities
  }

  /// The same model with its list and cloud mark set (DT+).
  public func with(source: ModelSource?, isRemote: Bool) -> CatalogModel {
    CatalogModel(
      file: file, name: name, family: family, capabilities: capabilities, isRemote: isRemote, source: source,
      isLocalOnly: isLocalOnly, details: details)
  }
}

/// A LoRA installed on the Draw Things server.
public struct CatalogLoRA: Identifiable, Equatable, Sendable {
  public var id: String { file }
  public let file: String
  public let name: String
  /// Model family the LoRA was made for; nil when the server does not say.
  public let family: String?
  /// The trigger word Draw Things keeps for it (its `prefix`); empty when there is none.
  public let trigger: String
  /// The weight suggested by its metadata, when there is one.
  public let defaultWeight: Double?
  /// The user's own lowest and highest weight for it (LoRA Advisor); nil is no limit.
  public let minWeight: Double?
  public let maxWeight: Double?
  /// The user's own kind for it (character, style, slider, edit, turbo) and, for a turbo LoRA, the settings it needs.
  public let category: String?
  public let steps: Int?
  public let guidance: Double?
  public let shift: Double?

  public init(
    file: String, name: String, family: String?, trigger: String = "", defaultWeight: Double? = nil,
    minWeight: Double? = nil, maxWeight: Double? = nil, category: String? = nil, steps: Int? = nil,
    guidance: Double? = nil, shift: Double? = nil
  ) {
    self.category = category
    self.steps = steps
    self.guidance = guidance
    self.shift = shift
    self.minWeight = minWeight
    self.maxWeight = maxWeight
    self.file = file
    self.name = name
    self.family = family
    self.trigger = trigger
    self.defaultWeight = defaultWeight
  }
}

/// Models of one family, for the grouped model menu.
public struct ModelFamilyGroup: Identifiable, Equatable, Sendable {
  public var id: String { family ?? "" }
  /// nil groups the models whose family is unknown.
  public let family: String?
  public let models: [CatalogModel]
}

/// The models of one list, by family (the DT+ picker).
public struct ModelSourceGroup: Identifiable, Equatable, Sendable {
  public var id: ModelSource { source }
  public let source: ModelSource
  public let families: [ModelFamilyGroup]
  public var count: Int { families.reduce(0) { $0 + $1.models.count } }
}

/// What the Draw Things server has installed, as DT Hub needs it.
public struct ModelCatalog: Equatable, Sendable {
  public let models: [CatalogModel]
  public let loras: [CatalogLoRA]
  /// How many files the server listed. Zero when its "Model browsing" option is off (spec §10).
  public let fileCount: Int
  /// Upscaler and face-restoration files installed on the server, for the Upscaler card.
  public let upscalers: [String]
  public let faceRestorers: [String]

  /// Every file the server listed.
  public let files: [String]

  public init(
    models: [CatalogModel], loras: [CatalogLoRA], fileCount: Int,
    upscalers: [String] = [], faceRestorers: [String] = [], files: [String] = []
  ) {
    self.files = files
    self.models = models
    self.loras = loras
    self.fileCount = fileCount
    self.upscalers = upscalers
    self.faceRestorers = faceRestorers
  }

  /// The same catalog with other LoRAs: everything else stays.
  public func with(loras: [CatalogLoRA]) -> ModelCatalog {
    ModelCatalog(
      models: models, loras: loras, fileCount: fileCount, upscalers: upscalers, faceRestorers: faceRestorers,
      files: files)
  }

  public static let empty = ModelCatalog(models: [], loras: [], fileCount: 0)

  /// True when a reachable server lists no files at all: its model browsing is off.
  public var isModelBrowsingDisabled: Bool { fileCount == 0 }

  /// The files the user can pick as another text encoder or VAE of a model: the server's `.ckpt` files that are not
  /// a model, a LoRA, an upscaler or a face restorer. Nothing says they fit: the user chooses.
  public var addableFiles: [String] {
    let taken = Set(models.map(\.file) + loras.map(\.file) + upscalers + faceRestorers)
    return files.filter { $0.hasSuffix(".ckpt") && !$0.contains("_lora_") && !taken.contains($0) }.sorted()
  }

  public func model(forFile file: String) -> CatalogModel? {
    models.first { $0.file == file }
  }

  /// Models grouped by family: families in alphabetical order, the unknown family last,
  /// models by name inside each group.
  public var modelsByFamily: [ModelFamilyGroup] { Self.groupedByFamily(models) }

  /// The models by list, then by family inside each (the DT+ picker): one group for each list that has models, in
  /// the order of `ModelSource.allCases`. A model without a list is not in any group.
  public var modelsBySource: [ModelSourceGroup] {
    ModelSource.allCases.compactMap { source in
      let ofSource = models.filter { $0.source == source }
      return ofSource.isEmpty ? nil : ModelSourceGroup(source: source, families: Self.groupedByFamily(ofSource))
    }
  }

  private static func groupedByFamily(_ models: [CatalogModel]) -> [ModelFamilyGroup] {
    let grouped = Dictionary(grouping: models, by: \.family)
    let families = grouped.keys.sorted { lhs, rhs in
      switch (lhs, rhs) {
      case (nil, _): false
      case (_, nil): true
      case let (l?, r?): l.localizedStandardCompare(r) == .orderedAscending
      }
    }
    return families.map { family in
      ModelFamilyGroup(
        family: family,
        models: grouped[family, default: []].sorted {
          $0.name.localizedStandardCompare($1.name) == .orderedAscending
        })
    }
  }
}
