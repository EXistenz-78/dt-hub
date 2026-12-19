import Foundation

/// The two requests of Ideogram's magic prompt and what their answers must look like. The LoRA first writes a brief, then the
/// JSON caption from the brief; the caption is cleaned the way Ideogram's own pipeline does it (and laid out for the
/// prompt field by `IdeogramCaptionText`).
enum IdeogramMagicPrompt {
  static let families: Set<String> = ["ideogram_4", "ideogram_4.6"]

  /// The user turn of both requests.
  static func userTurn(ratio: String, prompt: String) -> String {
    "Aspect ratio: \(ratio)\nPrompt: \(prompt)"
  }

  /// The brief of the first answer; nil when it is not the JSON asked for.
  static func brief(from answer: String) -> String? {
    guard let text = object(in: answer)?["prompt"] as? String, !text.isEmpty else { return nil }
    return text
  }

  /// The caption of the second answer, on one line, without the ratio and the boxes and with the keys in the order the image
  /// model was trained on; nil when the answer is not a caption.
  static func caption(from answer: String) -> String? {
    guard let root = object(in: answer), root["high_level_description"] is String,
      let deconstruction = root["compositional_deconstruction"] as? [String: Any], deconstruction["background"] is String,
      let elements = deconstruction["elements"] as? [[String: Any]],
      elements.allSatisfy({ $0["type"] is String && $0["desc"] is String })
    else { return nil }
    return members(
      root,
      [
        ("high_level_description", leaf),
        (
          "style_description",
          { value in
            (value as? [String: Any]).flatMap { style in
              members(style, ["aesthetics", "lighting", "photo", "medium", "art_style", "color_palette"].map { ($0, leaf) })
            }
          }
        ),
        (
          "compositional_deconstruction",
          { _ in
            let written = elements.compactMap { members($0, ["type", "text", "desc", "color_palette"].map { ($0, leaf) }) }
            guard written.count == elements.count else { return nil }
            return members(
              deconstruction, [("background", leaf), ("elements", { _ in "[" + written.joined(separator: ",") + "]" })])
          }
        ),
      ])
  }

  private static func object(in answer: String) -> [String: Any]? {
    let text = PromptBrief.withoutFences(PromptBrief.withoutThinking(answer))
    guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
    return (try? JSONSerialization.jsonObject(with: Data(text[start...end].utf8))) as? [String: Any]
  }

  /// A JSON object with only these keys, in this order; a key the object lacks is left out.
  private static func members(_ object: [String: Any], _ keys: [(String, (Any) -> String?)]) -> String? {
    var written: [String] = []
    for (key, write) in keys {
      guard let value = object[key] else { continue }
      guard let name = leaf(key), let text = write(value) else { return nil }
      written.append("\(name):\(text)")
    }
    return "{" + written.joined(separator: ",") + "}"
  }

  /// A string, a number or a list, as JSON text.
  private static func leaf(_ value: Any) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
    else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
