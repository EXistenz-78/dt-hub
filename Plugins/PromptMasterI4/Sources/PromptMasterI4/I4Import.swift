import Foundation

/// An Ideogram 4 caption read back from text (the Generation tab's prompt), and how it fills the tab.
enum I4Import {
  /// The longest text that is read.
  static let maxLength = 100_000
  static let maxElements = 200

  struct Caption: Equatable {
    var description = ""
    var mode: StyleMode = .photo
    /// The texts of `style_description`, by field.
    var styleTexts: [I4Field: String] = [:]
    var colors: [String] = []
    var background = ""
    var elements: [I4Caption.Element] = []
  }

  /// Nil for anything that is not a caption: plain text, broken JSON, JSON of another kind.
  static func parse(_ text: String) -> Caption? {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard trimmed.count <= maxLength, trimmed.hasPrefix("{"),
      let root = (try? JSONSerialization.jsonObject(with: Data(trimmed.utf8))) as? [String: Any]
    else { return nil }
    let overview = root["high_level_description"] as? String
    let style = root["style_description"] as? [String: Any]
    let composition = root["compositional_deconstruction"] as? [String: Any]
    guard overview != nil || style != nil || composition != nil else { return nil }

    var caption = Caption()
    caption.description = overview ?? ""
    caption.mode = style?["art_style"] != nil ? .art : .photo
    let keys: [(I4Field, String)] = [
      (.aesthetics, "aesthetics"), (.lighting, "lighting"), (.style, caption.mode == .art ? "art_style" : "photo"),
      (.medium, "medium"),
    ]
    for (field, key) in keys {
      let value = (style?[key] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      if !value.isEmpty { caption.styleTexts[field] = value }
    }
    caption.colors = colors(style?["color_palette"], limit: Palette.styleLimit)
    caption.background = composition?["background"] as? String ?? ""
    let items = composition?["elements"] as? [Any] ?? []
    caption.elements = items.compactMap { $0 as? [String: Any] }.prefix(maxElements).map { item in
      let type = (item["type"] as? String).flatMap(ElementType.init(rawValue:)) ?? .obj
      return I4Caption.Element(
        type: type, bbox: box(item["bbox"]), text: item["text"] as? String ?? "", desc: item["desc"] as? String ?? "",
        colors: colors(item["color_palette"], limit: Palette.elementLimit))
    }
    return caption
  }

  private static func colors(_ value: Any?, limit: Int) -> [String] {
    Array((value as? [Any] ?? []).compactMap { ($0 as? String).flatMap(Palette.normalize) }.prefix(limit))
  }

  private static func box(_ value: Any?) -> BBox? {
    guard let values = value as? [Any], values.count == 4 else { return nil }
    let numbers = values.compactMap { ($0 as? NSNumber)?.doubleValue }
    guard numbers.count == 4, numbers.allSatisfy({ $0.isFinite && abs($0) < 1e9 }) else { return nil }
    let whole = numbers.map { Int($0.rounded()) }
    return BBox.normalized(y0: whole[0], x0: whole[1], y1: whole[2], x1: whole[3])
  }
}

extension I4Document {
  /// The tab as the caption says, in place of what was there. A text that is exactly the names of terms of its lists ticks
  /// them; any other stays as text. Everything imported counts as written: the language model leaves it until it changes.
  func importing(_ caption: I4Import.Caption, catalog: I4Catalog) -> I4Document {
    var result = I4Document()
    result.nextElementID = nextElementID
    result.description = caption.description
    result.mode = caption.mode
    result.colors = caption.colors
    result.background = caption.background
    for (field, text) in caption.styleTexts {
      if let ids = catalog.terms(named: text, field: field, mode: caption.mode) {
        result.selection.formUnion(ids)
      } else {
        result.styleText[field.rawValue] = text
      }
    }
    for element in caption.elements {
      let id = result.addElement(type: element.type, bbox: element.bbox)
      result.updateElement(id) {
        $0.desc = element.desc
        $0.text = element.text
        $0.colors = element.colors
      }
    }
    for field in result.fields(catalog: catalog) where !field.input.isEmpty {
      result.written[field.id] = WrittenPhrase(text: field.raw, input: field.input)
    }
    return result
  }
}

extension I4Catalog {
  /// The terms whose English names, joined in the order of the categories, give exactly `text`; nil when there are none.
  func terms(named text: String, field: I4Field, mode: StyleMode) -> [String]? {
    let parts = text.components(separatedBy: ", ")
    var found: [PMTerm] = []
    var rest = parts[...]
    for category in categories(for: field, mode: mode) {
      guard let part = rest.first else { break }
      if let term = category.terms.first(where: { $0.en == part }) {
        found.append(term)
        rest.removeFirst()
      }
    }
    // Medium takes one term in all its categories.
    guard rest.isEmpty, field != .medium || found.count == 1 else { return nil }
    return found.map(\.id)
  }
}
