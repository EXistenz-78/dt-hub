import Foundation

/// The values of the Generation tab the series starts from (the plug-in reads them from the app's `context`).
struct BatchBase: Equatable {
  struct LoRA: Equatable {
    var file: String
    var weight: Double
  }

  var steps: Int?
  var guidanceScale: Double?
  var shift: Double?
  var cfgZeroInitSteps: Int?
  var seed: UInt32?
  var sampler: Int?
  var scheduler: Int?
  var loras: [LoRA] = []

  func value(of key: BatchPlusKey) -> Double? {
    switch key {
    case .steps: steps.map(Double.init)
    case .guidanceScale: guidanceScale
    case .shift: shift
    case .cfgZeroInitSteps: cfgZeroInitSteps.map(Double.init)
    case .seed: seed.map(Double.init)
    }
  }
}

/// A series of the Parameters mode: which values grow, by how much, and for how many passes.
struct ParameterBatch: Equatable {
  /// A LoRA a pass adds to those of the tab.
  struct ChosenLoRA: Equatable {
    var file: String
    var weight: Double
    var trigger = ""
  }

  var increments: [BatchPlusKey: Double] = [:]
  /// By LoRA file.
  var loraIncrements: [String: Double] = [:]
  /// The sampler of each pass from the first (the numbers Draw Things uses); passes beyond the list keep the tab's.
  var samplers: [Int] = []
  var count = 3
  var fixedSeed = true
  /// The scheduler of each pass from the first; passes beyond the list keep the tab's.
  var schedulers: [Int] = []
  /// The LoRAs of each pass from the first.
  var passLoras: [[ChosenLoRA]] = []

  /// Whether the LoRAs make one pass differ from another: a choice of a pass, or a weight that grows.
  var loraVaries = false

  var hasPassLoRAs: Bool { passLoras.prefix(count).contains { !$0.isEmpty } }
}

/// The `pipeline` the plug-in sends to DT Hub (`contribute`). Pure, so it can be tested. Never a preset, never a size.
enum BatchPlusBuilder {
  static let prefix = "Batch plus"
  /// The column of the samplers in `varying` and in the preview rows (the value is the sampler's number).
  static let samplerID = "sampler"
  /// The column of the schedulers (the value is the scheduler's number).
  static let schedulerID = "scheduler"

  /// The label of each varying value, for the pipeline's name and the passes' titles.
  static func label(_ key: BatchPlusKey, italian: Bool) -> String {
    switch key {
    case .steps: L.text(.steps, italian: italian)
    case .guidanceScale: L.text(.guidance, italian: italian)
    case .shift: L.text(.shift, italian: italian)
    case .cfgZeroInitSteps: L.text(.cfgZero, italian: italian)
    case .seed: L.text(.seed, italian: italian)
    }
  }

  /// The columns that vary: the numeric parameters in the order of the tab, then the LoRAs in the order of the card.
  /// Identifiers: the key's raw value, or `lora:<file>`.
  static func varying(_ batch: ParameterBatch, base: BatchBase) -> [String] {
    var result = BatchPlusKey.allCases.filter { batch.increments[$0] != nil }.map(\.rawValue)
    if !batch.samplers.isEmpty { result.append(samplerID) }
    if !batch.schedulers.isEmpty { result.append(schedulerID) }
    result += base.loras.filter { batch.loraIncrements[$0.file] != nil }.map { "lora:\($0.file)" }
    return result
  }

  private static func stem(_ file: String) -> String { (file as NSString).deletingPathExtension }

  static func columnLabel(_ id: String, italian: Bool) -> String {
    if id == samplerID { return L.text(.sampler, italian: italian) }
    if id == schedulerID { return L.text(.scheduler, italian: italian) }
    if id.hasPrefix("lora:") { return stem(String(id.dropFirst(5))) }
    return BatchPlusKey(rawValue: id).map { label($0, italian: italian) } ?? id
  }

  /// The value of every varying column at each pass, from the first one (the current values).
  static func preview(_ batch: ParameterBatch, from base: BatchBase) -> [[String: Double]] {
    let columns = varying(batch, base: base)
    return (0..<max(batch.count, 0)).map { k in
      var row: [String: Double] = [:]
      for id in columns {
        if id == samplerID || id == schedulerID {
          // Pass k takes the k-th chosen one; later passes keep the tab's.
          let (chosen, current) = id == samplerID ? (batch.samplers, base.sampler) : (batch.schedulers, base.scheduler)
          if k < chosen.count {
            row[id] = Double(chosen[k])
          } else if let current {
            row[id] = Double(current)
          }
        } else if id.hasPrefix("lora:") {
          let file = String(id.dropFirst(5))
          let start = base.loras.first { $0.file == file }?.weight ?? 0
          // The weight chosen for the pass wins over the increment.
          row[id] =
            loras(batch, pass: k).first { $0.file == file }?.weight
            ?? BatchPlusMath.values(base: start, increment: batch.loraIncrements[file] ?? 0, count: k + 1)[k]
        } else if let key = BatchPlusKey(rawValue: id) {
          row[id] = BatchPlusMath.values(base: base.value(of: key) ?? 0, increment: batch.increments[key] ?? 0, count: k + 1)[k]
        }
      }
      return row
    }
  }

  private static func loras(_ batch: ParameterBatch, pass k: Int) -> [ParameterBatch.ChosenLoRA] {
    batch.passLoras.indices.contains(k) ? batch.passLoras[k] : []
  }

  /// The LoRAs a pass (from 0) adds, without those that already have a column of their own.
  static func chosenLoRAs(_ batch: ParameterBatch, notIn columns: [String] = [], pass k: Int) -> [ParameterBatch.ChosenLoRA] {
    loras(batch, pass: k).filter { !columns.contains("lora:\($0.file)") }
  }

  /// A value of a column as it is read: the name of a sampler or scheduler, else the number.
  static func text(_ value: Double, of id: String, italian: Bool) -> String {
    switch id {
    case samplerID: SamplerNames.name(Int(value))
    case schedulerID: SchedulerNames.name(Int(value), italian: italian)
    default: number(value)
    }
  }

  /// A LoRA with its weight, as the titles and the preview write it.
  static func describe(_ lora: ParameterBatch.ChosenLoRA) -> String { "\(stem(lora.file)) \(number(lora.weight))" }

  private static func number(_ value: Double) -> String {
    value == value.rounded() ? String(Int(value)) : String(format: "%g", value)
  }

  private static func clampedSeed(_ value: Double) -> Int { Int(min(max(value, 0), 4_294_967_295)) }

  static func pipeline(_ batch: ParameterBatch, from base: BatchBase, italian: Bool = L.systemIsItalian) -> [String: Any] {
    let columns = varying(batch, base: base)
    let rows = preview(batch, from: base)
    let seedVaries = batch.increments[.seed] != nil
    var steps: [[String: Any]] = []
    for (k, row) in rows.enumerated() {
      var fields: [String: Any] = [:]
      var loras: [[String: Any]] = []
      var parts: [String] = []
      for id in columns {
        guard let value = row[id] else { continue }
        parts.append("\(columnLabel(id, italian: italian)) \(text(value, of: id, italian: italian))")
        if id == samplerID || id == schedulerID {
          fields[id] = Int(value)
        } else if id.hasPrefix("lora:") {
          loras.append(["file": String(id.dropFirst(5)), "weight": value])
        } else if let key = BatchPlusKey(rawValue: id) {
          switch key {
          case .steps, .cfgZeroInitSteps: fields[key.rawValue] = Int(value.rounded())
          case .seed: fields[key.rawValue] = clampedSeed(value)
          case .guidanceScale, .shift: fields[key.rawValue] = value
          }
        }
      }
      for lora in Self.loras(batch, pass: k) {
        var entry: [String: Any] = ["file": lora.file, "weight": lora.weight]
        if !lora.trigger.isEmpty { entry["trigger"] = lora.trigger }
        if let index = loras.firstIndex(where: { $0["file"] as? String == lora.file }) {
          loras[index] = entry
        } else {
          loras.append(entry)
        }
      }
      parts += chosenLoRAs(batch, notIn: columns, pass: k).map(describe)
      if seedVaries {
        fields["randomSeed"] = false
      } else if batch.fixedSeed {
        if let seed = base.seed { fields["seed"] = Int(seed) }
        fields["randomSeed"] = false
      }
      var step: [String: Any] = ["title": parts.joined(separator: " · "), "fields": fields]
      if !loras.isEmpty { step["loras"] = loras }
      steps.append(step)
    }
    var labels = columns.map { columnLabel($0, italian: italian) }
    if batch.hasPassLoRAs { labels.append("LoRA") }
    let names = labels.joined(separator: ", ")
    return ["name": "\(prefix) · \(names)", "steps": steps]
  }

  static func pipeline(prompts: [String], fixedSeed: Bool, seed: UInt32?, italian: Bool = L.systemIsItalian) -> [String: Any] {
    let steps: [[String: Any]] = prompts.enumerated().map { index, prompt in
      var fields: [String: Any] = ["prompt": prompt]
      if fixedSeed {
        if let seed { fields["seed"] = Int(seed) }
        fields["randomSeed"] = false
      }
      return ["title": L.format(.promptTitle, index + 1, italian: italian), "fields": fields]
    }
    return ["name": "\(prefix) · \(L.text(.modePrompts, italian: italian))", "steps": steps]
  }
}
