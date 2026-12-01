import Foundation

/// Messages between the app and a plug-in are JSON objects with a `type`; an unknown type gets
/// `{"type":"unsupported"}` and is not an error.
public enum PluginMessageType {
  public static let context = "context"
  public static let activate = "activate"
  public static let deactivate = "deactivate"
  /// App → plug-in: the project that is open and the folder for the plug-in's state in it (`PluginProject`).
  public static let project = "project"
  public static let notice = "notice"
  /// Plug-in → app: values, LoRAs, pictures, a pipeline (`PluginContribution`).
  public static let contribute = "contribute"
  /// Plug-in → app: the lowest, default and highest weight of one LoRA (`{"file", "min", "base", "max"}`; a missing or
  /// null value is cleared).
  public static let loraWeights = "loraWeights"
  /// Plug-in → app: the trigger word, category and turbo settings of one LoRA (`{"file", "trigger", "category", "steps",
  /// "guidance", "shift"}`; a key that is missing is kept, `null` is cleared, a value is set; trigger `""` = no trigger).
  public static let loraSettings = "loraSettings"
  /// Plug-in → app: presets to add to the Preset menu (`PluginPresets`).
  public static let presets = "presets"
  /// Plug-in → app: a question for the language model; the answer is `{"type":"llm","text":…}`.
  public static let llm = "llm"
  /// App → plug-in: the app asks a plug-in that guides a pipeline for its next pass (`SessionNextRequest`); the answer is
  /// the pass or `{"done":true}` (`SessionAnswer`).
  public static let sessionNext = "session.next"
  /// App → plug-in: the guided pipeline is over (`PluginSessionReason`).
  public static let sessionEnd = "session.end"
  /// App → plug-in: capture what the plug-in needs to guide a pipeline again later, for the queue (`PluginQueue`).
  public static let queueCapture = "queue.capture"
  /// App → plug-in: rebuild the guided pipeline from what `queue.capture` gave, and propose it (`PluginQueue`).
  public static let queuePrepare = "queue.prepare"
  /// App → plug-in: an agent calls a tool the manifest declared (`PluginToolCall`); the answer is `tool.result`.
  public static let toolCall = "tool.call"
  public static let toolResult = "tool.result"
  /// The answer to a message the app could not use: `{"type":"error","text":…}`.
  public static let error = "error"
  public static let unsupported = "unsupported"
  public static let ok = "ok"

  /// The `type` of a JSON message, if it is one.
  public static func of(_ data: Data) -> String? {
    (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["type"] as? String
  }

  /// `{"type":"error","text":text}` as data.
  public static func failure(_ text: String) -> Data {
    (try? JSONSerialization.data(withJSONObject: ["type": error, "text": text])) ?? bare(error)
  }

  /// `{"type": type}` as data.
  public static func bare(_ type: String) -> Data {
    Data(#"{"type":"\#(type)"}"#.utf8)
  }
}

/// App → plug-in: a project was opened. The plug-in keeps its state in `folder` (`state.json`) and loads what is there;
/// `adoptLegacy` is true once, for the first project ever, so a plug-in can move the state it had before projects into it.
public struct PluginProject: Codable, Equatable, Sendable {
  public var type = PluginMessageType.project
  public var name: String
  /// The plug-in's own folder inside the project; the app has created it.
  public var folder: String
  public var adoptLegacy: Bool

  public init(name: String, folder: String, adoptLegacy: Bool = false) {
    self.name = name
    self.folder = folder
    self.adoptLegacy = adoptLegacy
  }
}

/// A language model of the models folder, as a plug-in is told about it (`PluginContext.languageModels`).
public struct PluginLanguageModel: Codable, Equatable, Sendable {
  /// The name `llm`'s `model` asks for (the path below the models folder).
  public var name: String
  /// Its folder, to read files that come with the model.
  public var path: String
  /// True for a vision-language model: it can be given images.
  public var supportsImages: Bool
  /// The family the user assigned it to in Settings › LLM: "*" = all others, else the family key (Draw Things
  /// `version`); absent = none. Optional, an addition to contract 1.
  public var family: String?
  /// What it is for: "enhance", "describe", "both" or "plugins". Absent when the app does not say.
  public var use: String?

  public init(name: String, path: String, supportsImages: Bool, family: String? = nil, use: String? = nil) {
    self.name = name
    self.path = path
    self.supportsImages = supportsImages
    self.family = family
    self.use = use
  }
}

/// What the app knows about writing prompts for a model family (the guide Enhance Prompt follows).
public struct PluginPromptGuide: Codable, Equatable, Sendable {
  /// The family as the app names it ("Qwen Image 2.1").
  public var label: String
  /// The family reads a negative prompt.
  public var usesNegative: Bool
  /// The notes, a bullet list in English.
  public var notes: String
  /// The whole Family prompt, placeholders resolved: the rule for the answer and the notes. Absent from older apps.
  public var familyPrompt: String?
  /// How long the prompt should be, and the most it can be (words, or tags for some families), as the Family prompt says.
  public var words: String?
  public var maxWords: String?

  public init(
    label: String, usesNegative: Bool, notes: String, familyPrompt: String? = nil, words: String? = nil,
    maxWords: String? = nil
  ) {
    self.label = label
    self.usesNegative = usesNegative
    self.notes = notes
    self.familyPrompt = familyPrompt
    self.words = words
    self.maxWords = maxWords
  }
}

/// A LoRA of the server as a plug-in sees it (`PluginContext.loraCatalog`): the trigger word and the weight are the
/// ones of the app's LoRA manager.
public struct PluginCatalogLoRA: Codable, Equatable, Sendable {
  public var file: String
  public var name: String
  /// The family the LoRA was made for; left out when the server does not say.
  public var family: String?
  /// Empty when the LoRA has none.
  public var trigger: String
  public var weight: Double
  /// The user's lowest and highest weight for the LoRA; left out when there is no limit.
  public var minWeight: Double?
  public var maxWeight: Double?
  /// The user's kind for the LoRA (character, style, slider, edit, turbo) and, for a turbo one, the settings it needs;
  /// left out when not set.
  public var category: String?
  public var steps: Int?
  public var guidance: Double?
  public var shift: Double?

  public init(_ lora: CatalogLoRA) {
    category = lora.category
    steps = lora.steps
    guidance = lora.guidance
    shift = lora.shift
    minWeight = lora.minWeight
    maxWeight = lora.maxWeight
    file = lora.file
    name = lora.name
    family = lora.family
    trigger = lora.trigger
    weight = lora.defaultWeight ?? 1
  }
}

/// The part of the start image that fills the canvas of the Generation, in pixels of the image counted from the top-left
/// (`FramingMath.cropRect` with the framing of the Control tab). It can be larger than the image (zoom below 0: the part
/// outside is margin the model regenerates) or smaller (zoom above 0: only a part of the image is used).
public struct PluginImageWindow: Codable, Equatable, Sendable {
  public var x: Double
  public var y: Double
  public var width: Double
  public var height: Double
  /// The turn of the image about its centre, in degrees clockwise, when the Control tab has turned it. Absent (nil)
  /// when it is not turned. The window above is the cut before the turn.
  public var rotation: Double?

  public init(x: Double, y: Double, width: Double, height: Double, rotation: Double? = nil) {
    self.x = x
    self.y = y
    self.width = width
    self.height = height
    self.rotation = rotation
  }
}

/// The last result of the project, as a file (`PluginContext.lastResult`).
public struct PluginLastResult: Codable, Equatable, Sendable {
  public var path: String
  public var name: String

  public init(path: String, name: String) {
    self.path = path
    self.name = name
  }
}

/// App → plug-in: where the app stands (sent when the plug-in is activated, when the model, its parameters or the
/// start image change, and when the user comes back to a tab).
public struct PluginContext: Codable, Equatable, Sendable {
  public var type = PluginMessageType.context
  public var model: String?
  public var family: String?
  public var parameters: GenerationParameters
  /// A folder the plug-in can exchange image files through.
  public var tempFolder: String
  /// The start image of the Control tab: the path of its file. Absent when there is none.
  public var startImage: String?
  /// The Moodboard pictures that are on, as files, in the order of the thumbnails. Absent when there are none.
  public var moodboard: [String]?
  /// The language models of the models folder. Absent when the app has none to list.
  public var languageModels: [PluginLanguageModel]?
  /// The Generation tab's prompt ("" when empty). Absent from an app that does not send it.
  public var prompt: String?
  public var negativePrompt: String?
  /// The strength the start image is used with (0…1), as the Control tab shows it. Absent without a start image.
  public var strength: Double?
  /// How to write prompts for the family of the chosen model. Absent when the app has no guide for it.
  public var promptGuide: PluginPromptGuide?
  /// The LoRAs of the server, with the user's trigger words and weights. Always sent by the app, even empty (no LoRA,
  /// no server): a plug-in that does not find the key is talking to an older app.
  public var loraCatalog: [PluginCatalogLoRA]?
  /// Where the start image sits in the canvas of the Generation (the framing of the Control tab). Absent without a start
  /// image or from an older app.
  public var startImageWindow: PluginImageWindow?
  /// The start image as it is in the canvas of the Generation (the size of the canvas): cut, zoomed, turned and with the
  /// margins filled as the Control tab has it, without the Brush drawing. A PNG in the `tempFolder`. Absent without a
  /// start image or from an older app. A plug-in whose user draws on the start image shows this one and sends what it
  /// draws as `paint` with `space: "canvas"`.
  public var startImageFramed: String?
  /// The newest result of the open project (the first of the Results strip): its file. Absent when there is none or from an
  /// older app.
  public var lastResult: PluginLastResult?
  /// True when the app takes the `loraSettings` message (trigger, category, turbo settings). Absent from an older app.
  public var loraSettings: Bool?
  /// True when the server is the custom one DT Hub brings (the seamless tiling needs it); false for any other (a remote
  /// server, the Draw Things app, another gRPC). Absent from an older app.
  public var customServer: Bool?
  /// True: a pipeline step and a contribution can set `scheduler`. Absent from an older app.
  public var schedulerField: Bool? = true

  public init(
    model: String?, family: String?, parameters: GenerationParameters, tempFolder: String, startImage: String? = nil,
    moodboard: [String]? = nil, languageModels: [PluginLanguageModel]? = nil, prompt: String? = nil,
    negativePrompt: String? = nil, strength: Double? = nil, promptGuide: PluginPromptGuide? = nil,
    loraCatalog: [PluginCatalogLoRA]? = nil, startImageWindow: PluginImageWindow? = nil,
    lastResult: PluginLastResult? = nil, startImageFramed: String? = nil,
    loraSettings: Bool? = nil, customServer: Bool? = nil
  ) {
    self.customServer = customServer
    self.loraSettings = loraSettings
    self.startImageFramed = startImageFramed
    self.lastResult = lastResult
    self.startImageWindow = startImageWindow
    self.loraCatalog = loraCatalog
    self.promptGuide = promptGuide
    self.prompt = prompt
    self.negativePrompt = negativePrompt
    self.strength = strength
    self.model = model
    self.family = family
    self.parameters = parameters
    self.tempFolder = tempFolder
    self.startImage = startImage
    self.moodboard = moodboard
    self.languageModels = languageModels
  }
}

/// Plug-in → app: a line to show to the user.
public struct PluginNotice: Codable, Equatable, Sendable {
  public var type = PluginMessageType.notice
  public var text: String
  public var isError: Bool

  public init(text: String, isError: Bool = false) {
    self.text = text
    self.isError = isError
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    text = try container.decode(String.self, forKey: .text)
    isError = (try? container.decodeIfPresent(Bool.self, forKey: .isError)) ?? false
  }
}
