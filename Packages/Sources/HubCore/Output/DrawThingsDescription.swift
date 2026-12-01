import Foundation
import HubKit

/// The "Description" Draw Things writes in a picture: the prompt, the negative prompt on lines of its own starting with
/// "-" (left out when empty), and a last line of parameters ("Steps: 13, Sampler: …"). It is all that is left of some
/// pictures, whose "UserComment" is missing.
enum DrawThingsDescription {
  /// Nil when the text does not end with such a line of parameters.
  static func job(from text: String) -> GenerationJob? {
    var lines = text.components(separatedBy: .newlines)
    while lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { lines.removeLast() }
    guard let last = lines.popLast(), last.hasPrefix("Steps: ") else { return nil }
    // "key: value" pairs; a piece without a colon belongs to the value before it (a name with a comma).
    var fields: [(key: String, value: String)] = []
    for piece in last.components(separatedBy: ", ") {
      if let colon = piece.range(of: ": ") {
        fields.append((String(piece[..<colon.lowerBound]), String(piece[colon.upperBound...])))
      } else if !fields.isEmpty {
        fields[fields.count - 1].value += ", " + piece
      }
    }
    func value(_ key: String) -> String? { fields.first { $0.key == key }?.value }
    func number(_ key: String) -> Double? { value(key).flatMap(Double.init) }
    let size = value("Size")?.split(separator: "x").compactMap { Int($0) } ?? []
    guard let steps = number("Steps"), size.count == 2 else { return nil }

    var parameters = GenerationParameters()
    parameters.steps = Int(steps)
    (parameters.width, parameters.height) = (size[0], size[1])
    if let name = value("Sampler"), let sampler = Sampler.allCases.first(where: { $0.displayName == name }) {
      parameters.sampler = sampler
    }
    if let scale = number("Guidance Scale") { parameters.guidanceScale = scale }
    if let seed = value("Seed").flatMap(UInt32.init) {
      parameters.seed = seed
      parameters.randomSeed = false
    }
    // The shift written is the one used: it must not be computed again from the size.
    if let shift = number("Shift") {
      parameters.shift = shift
      parameters.resolutionDependentShift = false
    }
    if let skip = value("CLIP Skip").flatMap(Int.init) { parameters.advanced.clipSkip = skip }
    if let refiner = value("Refiner") {
      parameters.advanced.refinerModel = refiner
      if let start = value("Refiner Start")?.split(separator: " ").first.flatMap({ Double($0) }) {
        parameters.advanced.refinerStart = start / 100
      }
    }
    // "LoRA1 Model" / "LoRA1 Weight" (Draw Things) and "LoRA Model" / "LoRA Weight" (DT Hub), in pairs.
    for field in fields where field.key.hasPrefix("LoRA") {
      if field.key.hasSuffix(" Model") {
        parameters.loras.append(LoRASelection(file: field.value, weight: 1))
      } else if field.key.hasSuffix(" Weight"), let weight = Double(field.value), !parameters.loras.isEmpty {
        parameters.loras[parameters.loras.count - 1].weight = weight
      }
    }

    let negativeStart = lines.firstIndex { $0.hasPrefix("-") }
    let prompt = lines[..<(negativeStart ?? lines.endIndex)].joined(separator: "\n")
    let negative = negativeStart.map { String(lines[$0...].joined(separator: "\n").dropFirst()) } ?? ""
    return GenerationJob(
      prompt: prompt, negativePrompt: negative, model: value("Model") ?? "", parameters: parameters,
      imageStrength: number("Strength"))
  }
}
