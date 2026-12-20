import Foundation

/// Ideogram's JSON caption is read by a person laid out on many lines and by the model on one, as it was trained. Both ways
/// only touch the space between the tokens: keys, their order and the text of the strings stay as they are.
public enum IdeogramCaptionText {
  /// `prompt` on one line when it is a caption or an instruction caption (an edit); any other text as it is.
  public static func forModel(_ prompt: String) -> String {
    guard prompt.hasPrefix("{"),
      let root = (try? JSONSerialization.jsonObject(with: Data(prompt.utf8))) as? [String: Any],
      root["compositional_deconstruction"] != nil || root["instruction_caption"] != nil
    else { return prompt }
    return compact(prompt)
  }

  /// The JSON without the space between its tokens.
  public static func compact(_ json: String) -> String {
    var out = ""
    var inString = false, escaped = false
    for character in json {
      if inString {
        out.append(character)
        if escaped {
          escaped = false
        } else if character == "\\" {
          escaped = true
        } else if character == "\"" {
          inString = false
        }
      } else if !character.isWhitespace {
        out.append(character)
        inString = character == "\""
      }
    }
    return out
  }

  /// One member to a line, two spaces for each level; a list of plain values (a box, a palette) stays on its line.
  public static func indented(_ json: String) -> String {
    let text = Array(compact(json))
    var out = ""
    var depth = 0, index = 0
    var inString = false, escaped = false
    func newLine() { out += "\n" + String(repeating: "  ", count: depth) }
    /// The end of the list opening at `start`, when it holds no object or list.
    func flatListEnd(_ start: Int) -> Int? {
      var inString = false, escaped = false
      for i in (start + 1)..<text.count {
        let c = text[i]
        if inString {
          if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { inString = false }
        } else if c == "\"" {
          inString = true
        } else if c == "{" || c == "[" {
          return nil
        } else if c == "]" {
          return i
        }
      }
      return nil
    }
    while index < text.count {
      let character = text[index]
      if inString {
        out.append(character)
        if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
      } else if character == "[", let end = flatListEnd(index) {
        var quoted = false, skip = false
        for c in text[index...end] {
          out.append(c)
          if quoted {
            if skip { skip = false } else if c == "\\" { skip = true } else if c == "\"" { quoted = false }
          } else if c == "\"" {
            quoted = true
          } else if c == "," {
            out.append(" ")
          }
        }
        index = end
      } else if character == "{" || character == "[" {
        out.append(character)
        let close: Character = character == "{" ? "}" : "]"
        if index + 1 < text.count, text[index + 1] == close {
          out.append(close)
          index += 1
        } else {
          depth += 1
          newLine()
        }
      } else if character == "}" || character == "]" {
        depth -= 1
        newLine()
        out.append(character)
      } else if character == "," {
        out.append(character)
        newLine()
      } else if character == ":" {
        out += ": "
      } else {
        out.append(character)
        inString = character == "\""
      }
      index += 1
    }
    return out
  }
}
