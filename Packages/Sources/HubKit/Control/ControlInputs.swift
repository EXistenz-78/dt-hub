import CoreGraphics
import Foundation

/// An image the user gave to the Control tab, kept as a copy in the app's Control folder so the
/// original (or a Results image) can go away without breaking the input (tab Control spec §4).
public struct ReferenceImage: Identifiable, Equatable, Codable, Sendable {
  public enum Source: Equatable, Codable, Sendable {
    /// A file chosen or dropped from the Finder; the path is only for showing where it came from.
    case file(path: String)
    /// An image of the Results window.
    case result
    case pasteboard
    /// A square or a canvas of one colour, made with the colour picker.
    case color
    /// Given by a plug-in (from M8).
    case plugin(id: String)
  }

  public let id: UUID
  public let name: String
  public let pixelWidth: Int
  public let pixelHeight: Int
  public let source: Source
  /// The copy, in the Control folder.
  public let fileName: String

  public init(id: UUID, name: String, pixelWidth: Int, pixelHeight: Int, source: Source, fileName: String) {
    self.id = id
    self.name = name
    self.pixelWidth = pixelWidth
    self.pixelHeight = pixelHeight
    self.source = source
    self.fileName = fileName
  }
}

/// How the start image sits in the canvas (spec: outpaint §3). `zoom` 0 is "fill" (the image fills the
/// canvas and is cut); below 0 the image is smaller and leaves margins to regenerate (outpaint); above
/// 0 it is larger and only a part of it is used.
public struct Framing: Equatable, Codable, Sendable {
  public static let zoomRange = -100.0...100.0
  /// Degrees, clockwise, about the centre of the image.
  public static let rotationRange = -180.0...180.0

  /// −100…+100; 0 fills the canvas.
  public var zoom: Double
  /// Where the cut falls on the axis where the image and the canvas do not coincide: -1 puts the
  /// image against the start (left or top) of the canvas, 0 centres it, 1 against the end.
  public var offsetX: Double
  public var offsetY: Double
  /// −180…+180 degrees, clockwise, about the centre of the image; what the turn leaves uncovered is margin.
  public var rotation: Double

  public init(zoom: Double = 0, offsetX: Double = 0, offsetY: Double = 0, rotation: Double = 0) {
    self.zoom = zoom
    self.offsetX = offsetX
    self.offsetY = offsetY
    self.rotation = rotation
  }

  public func clamped() -> Framing {
    Framing(
      zoom: min(Self.zoomRange.upperBound, max(Self.zoomRange.lowerBound, zoom)),
      offsetX: min(1, max(-1, offsetX)), offsetY: min(1, max(-1, offsetY)),
      rotation: min(Self.rotationRange.upperBound, max(Self.rotationRange.lowerBound, rotation)))
  }

  /// Lenient: a missing field takes its default and an old `mode` is ignored.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    zoom = (try? container.decodeIfPresent(Double.self, forKey: .zoom)) ?? 0
    offsetX = (try? container.decodeIfPresent(Double.self, forKey: .offsetX)) ?? 0
    offsetY = (try? container.decodeIfPresent(Double.self, forKey: .offsetY)) ?? 0
    rotation = (try? container.decodeIfPresent(Double.self, forKey: .rotation)) ?? 0
    self = clamped()
  }
}

/// What the outpaint puts in the margins of the canvas (spec: outpaint §4). With `edges` the image's own
/// edge pixels are stretched outwards and the margins are sent in the mask (inpaint models, and the
/// Edit models without an outpaint LoRA). The outpaint LoRAs for the Edit models are different:
/// they are told to fill a flat colour (the Qwen one "the solid gray areas", the Flux one "the green
/// spaces") and want no mask, so with `gray` or `green` the margins are that colour and nothing is
/// masked (measured on Qwen Image 2.1 with q21_outpaint_v2: edges + mask kept the stretched stripes).
public enum MarginFill: String, Codable, Sendable, CaseIterable {
  case edges
  case gray
  case green

  /// Whether the margins go into the mask.
  public var sendsMask: Bool { self == .edges }

  /// The fill the selected LoRAs ask for: an outpaint LoRA (the word is in its file name or its
  /// trigger) asks for green when the trigger names the green spaces and for gray otherwise; with
  /// none, `edges`.
  public static func automatic(loras: [LoRASelection]) -> MarginFill {
    for lora in loras {
      let name = lora.file.lowercased()
      let trigger = lora.trigger.lowercased()
      if name.contains("outpaint") || trigger.contains("outpaint") {
        return trigger.contains("green") ? .green : .gray
      }
    }
    return .edges
  }
}

/// What Draw Things does with the inpaint mask (tab Control spec §3). The defaults are Draw Things'.
public struct MaskSettings: Equatable, Codable, Sendable {
  /// How much the edge of the mask is softened (`maskBlur`).
  public var blur: Double
  /// How far the area around the mask is taken in (`maskBlurOutset`).
  public var outset: Int
  /// Keeps the original pixels outside the mask after the generation (`preserveOriginalAfterInpaint`).
  public var preserveOriginal: Bool

  public static let blurRange = 0.0...30.0
  public static let outsetRange = 0...100

  public init(blur: Double = 1.5, outset: Int = 0, preserveOriginal: Bool = true) {
    self.blur = blur
    self.outset = outset
    self.preserveOriginal = preserveOriginal
  }

  public func clamped() -> MaskSettings {
    MaskSettings(
      blur: min(Self.blurRange.upperBound, max(Self.blurRange.lowerBound, blur)),
      outset: min(Self.outsetRange.upperBound, max(Self.outsetRange.lowerBound, outset)),
      preserveOriginal: preserveOriginal)
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    blur = (try? container.decodeIfPresent(Double.self, forKey: .blur)) ?? 1.5
    outset = (try? container.decodeIfPresent(Int.self, forKey: .outset)) ?? 0
    preserveOriginal = (try? container.decodeIfPresent(Bool.self, forKey: .preserveOriginal)) ?? true
    self = clamped()
  }
}

/// The inpaint mask the tab holds: a PNG copy in the Control folder, drawn in the start image's
/// own coordinates (so it follows the framing), and how much of the image it covers.
public struct MaskReference: Equatable, Codable, Sendable {
  public let fileName: String
  /// 0…1, the share of the image the mask covers.
  public let coverage: Double

  public init(fileName: String, coverage: Double) {
    self.fileName = fileName
    self.coverage = coverage
  }
}

/// The drawing the tab holds over the start image (the Brush tool): a PNG with transparency in the
/// Control folder, in the image's own coordinates, put over the image when a RUN is prepared.
public struct PaintReference: Equatable, Codable, Sendable {
  public let fileName: String

  public init(fileName: String) {
    self.fileName = fileName
  }
}

/// One image of the Moodboard (tab Control spec §3): its picture and the switch. Every picture
/// that is on counts the same: Draw Things gives the same weight to every picture above 0 on the
/// models that read the Moodboard (measured, 2 October 2026), so there are no shares yet (§4.1).
public struct MoodboardEntry: Identifiable, Equatable, Codable, Sendable {
  public var id: UUID { image.id }
  public var image: ReferenceImage
  public var isOn: Bool

  public init(image: ReferenceImage, isOn: Bool = true) {
    self.image = image
    self.isOn = isOn
  }
}

/// Decodes what it can: a damaged element becomes nil instead of failing the whole list.
struct Lossy<Value: Decodable>: Decodable {
  let value: Value?

  init(from decoder: any Decoder) throws {
    value = try? decoder.singleValueContainer().decode(Value.self)
  }
}

/// Everything the Control tab holds (spec §4). Saved as `control.json`.
public struct ControlInputs: Equatable, Codable, Sendable {
  public var image: ReferenceImage?
  /// The Moodboard, in the order of the thumbnails.
  public var moodboard: [MoodboardEntry]
  public var framing: Framing
  /// The inpaint mask, over the start image. Never without it: the mask goes when the image goes.
  public var mask: MaskReference?
  public var maskSettings: MaskSettings
  /// The Brush drawing over the start image. Like the mask, it goes when the image goes.
  public var paint: PaintReference?
  /// nil = automatic: 100 % for the Edit models and with a mask (the painted area is regenerated
  /// whole), 70 % for the others (at 100 % a normal image-to-image ignores the image). The
  /// user's choice, once made, wins.
  public var strength: Double?
  /// What fills the margins when the image is smaller than the canvas. nil = automatic: from the
  /// LoRAs of the job (`MarginFill.automatic`). The user's choice, once made, wins.
  public var marginFill: MarginFill?
  /// The local edit in progress (a crop being retouched). Like the mask, it goes when the image goes.
  public var localEdit: LocalEditSession?

  public init(
    image: ReferenceImage? = nil, framing: Framing = Framing(), strength: Double? = nil,
    moodboard: [MoodboardEntry] = [], mask: MaskReference? = nil, maskSettings: MaskSettings = MaskSettings(),
    paint: PaintReference? = nil, marginFill: MarginFill? = nil, localEdit: LocalEditSession? = nil
  ) {
    self.localEdit = localEdit
    self.marginFill = marginFill
    self.paint = paint
    self.mask = mask
    self.maskSettings = maskSettings
    self.image = image
    self.framing = framing
    self.strength = strength
    self.moodboard = moodboard
  }

  /// The strength that is sent and shown, within 0…1. A mask, or margins to regenerate, make the
  /// automatic strength 100%.
  public func effectiveStrength(editModel: Bool, hasMargins: Bool = false) -> Double {
    min(1, max(0, strength ?? (editModel || mask != nil || hasMargins ? 1.0 : 0.7)))
  }

  /// Lenient, like the other saved files: a missing or unreadable field takes its default.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    image = try? container.decodeIfPresent(ReferenceImage.self, forKey: .image)
    framing = (try? container.decodeIfPresent(Framing.self, forKey: .framing)) ?? Framing()
    strength = try? container.decodeIfPresent(Double.self, forKey: .strength)
    marginFill = try? container.decodeIfPresent(MarginFill.self, forKey: .marginFill)
    // A mask belongs to an image: one without it is not kept.
    mask = image == nil ? nil : try? container.decodeIfPresent(MaskReference.self, forKey: .mask)
    maskSettings = (try? container.decodeIfPresent(MaskSettings.self, forKey: .maskSettings)) ?? MaskSettings()
    paint = image == nil ? nil : try? container.decodeIfPresent(PaintReference.self, forKey: .paint)
    localEdit = image == nil ? nil : try? container.decodeIfPresent(LocalEditSession.self, forKey: .localEdit)
    moodboard = ((try? container.decodeIfPresent([Lossy<MoodboardEntry>].self, forKey: .moodboard)) ?? [])
      .compactMap(\.value)
  }
}

/// What a RUN sends besides the job: the start image already framed to the canvas size. Not
/// `Codable`: images do not go into the PNG metadata.
public struct GenerationInputs: Sendable {
  public var image: CGImage?
  /// The inpaint mask at the canvas size: transparent pixels are regenerated, opaque ones kept.
  public var mask: CGImage?
  /// Asks Draw Things for its inpaint control (see `JobMapper`).
  public var enableInpainting: Bool
  /// The Moodboard's pictures that are on, in order.
  public var hints: [GenerationHint]
  /// Set only when the margins of the canvas hold a flat fill that `mask` does not mark: a mask like it with the
  /// margins transparent too. Not sent: it tells what happens after the RUN that those pixels are not the picture's.
  public var margins: CGImage?

  public init(image: CGImage? = nil, hints: [GenerationHint] = [], mask: CGImage? = nil, enableInpainting: Bool = false) {
    self.image = image
    self.hints = hints
    self.mask = mask
    self.enableInpainting = enableInpainting
  }

  public static let none = GenerationInputs()

  public var isEmpty: Bool { image == nil && mask == nil && hints.isEmpty }
}

/// One Moodboard picture of a RUN: encoded image data (PNG) and its weight (1: all count the same).
public struct GenerationHint: Sendable {
  public let imageData: Data
  public let weight: Double

  public init(imageData: Data, weight: Double = 1) {
    self.imageData = imageData
    self.weight = weight
  }
}
