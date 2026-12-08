import Foundation

/// A LoRA chosen for one pass: it goes with those of the tab's card.
struct PassLoRA: Equatable, Codable {
  var file: String
  var weight: Double
}

/// A LoRA every pass takes; its weight can grow from one pass to the next.
struct AllPassLoRA: Equatable, Codable {
  var file: String
  /// The weight of the first pass.
  var weight: Double
  /// As typed, like the other increments; empty or zero: the weight does not vary.
  var increment: String

  init(file: String, weight: Double, increment: String = "") {
    self.file = file
    self.weight = weight
    self.increment = increment
  }

  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    file = try c.decode(String.self, forKey: .file)
    weight = try c.decode(Double.self, forKey: .weight)
    increment = (try? c.decodeIfPresent(String.self, forKey: .increment)) ?? ""
  }

  private enum CodingKeys: String, CodingKey { case file, weight, increment }
}

/// An element of a saved list that may not read without costing the rest of the list.
private struct Lenient<Value: Decodable>: Decodable {
  let value: Value?
  init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
}

/// What the plug-in remembers for a project: the mode, the increments (as typed, so nothing the user wrote is lost),
/// the number of passes, the fixed-seed box and the prompts.
struct BatchPlusSession: Equatable, Codable {
  enum Mode: String, Codable { case parameters, prompts }

  static let passRange = 2...50
  static let warnFrom = 20

  var mode: Mode = .parameters
  /// By key (`steps`, `guidanceScale`…) or `lora:<file>`.
  var increments: [String: String] = [:]
  var count = 3
  var fixedSeed = true
  var promptText = ""
  /// Prompt mode: how the lists of terms meet.
  var pairing: PromptTemplate.Pairing = .inOrder
  /// The samplers chosen to vary, in the order chosen: pass *k* uses the *k*-th one; the passes after the last one keep
  /// the tab's sampler. At most one per pass.
  var samplers: [Int] = []
  /// The schedulers chosen to vary, as the samplers: pass *k* uses the *k*-th one, the later ones the tab's.
  var schedulers: [Int] = []
  /// The LoRAs of each pass (the index is the pass minus one). Those of the passes beyond `count` are kept, not sent.
  var passLoras: [[PassLoRA]] = []
  /// The LoRAs of every pass.
  var allLoras: [AllPassLoRA] = []

  init() {}

  /// Lenient: a state saved before a field existed still loads.
  init(from decoder: any Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? .parameters
    increments = (try? c.decodeIfPresent([String: String].self, forKey: .increments)) ?? [:]
    count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? 3
    fixedSeed = (try? c.decodeIfPresent(Bool.self, forKey: .fixedSeed)) ?? true
    promptText = (try? c.decodeIfPresent(String.self, forKey: .promptText)) ?? ""
    // Before 1.4 there was only a shuffle box.
    let legacy = try? decoder.container(keyedBy: LegacyKeys.self)
    let shuffled = (try? legacy?.decodeIfPresent(Bool.self, forKey: .shuffle)) ?? false
    pairing = (try? c.decodeIfPresent(PromptTemplate.Pairing.self, forKey: .pairing)) ?? (shuffled ? .shuffle : .inOrder)
    samplers = (try? c.decodeIfPresent([Int].self, forKey: .samplers)) ?? []
    // Entry by entry: one that cannot be read does not take the others away. A broken pass stays, empty, so the
    // later ones keep their place.
    let kept = (try? c.decodeIfPresent([Lenient<Int>].self, forKey: .schedulers)) ?? []
    schedulers = kept.compactMap(\.value).filter(SchedulerNames.names.indices.contains)
    let passes = (try? c.decodeIfPresent([Lenient<[Lenient<PassLoRA>]>].self, forKey: .passLoras)) ?? []
    passLoras = passes.map { ($0.value ?? []).compactMap(\.value) }
    let all = (try? c.decodeIfPresent([Lenient<AllPassLoRA>].self, forKey: .allLoras)) ?? []
    allLoras = all.compactMap(\.value)
  }

  private enum CodingKeys: String, CodingKey { case mode, increments, count, fixedSeed, promptText, samplers, pairing, schedulers, passLoras, allLoras }
  private enum LegacyKeys: String, CodingKey { case shuffle }

  /// How many samplers there can be: one per pass.
  var samplerLimit: Int { min(max(count, Self.passRange.lowerBound), Self.passRange.upperBound) }

  /// Never more samplers, or schedulers, than passes.
  mutating func trimSamplers() {
    if samplers.count > samplerLimit { samplers = Array(samplers.prefix(samplerLimit)) }
    if schedulers.count > samplerLimit { schedulers = Array(schedulers.prefix(samplerLimit)) }
  }

  var hasTooManySamplers: Bool { samplers.count > samplerLimit || schedulers.count > samplerLimit }

  /// Adds a LoRA to a pass (counted from 1); one the pass already has stays as it is.
  mutating func add(_ lora: PassLoRA, toPass pass: Int) {
    guard Self.passRange.upperBound >= pass, pass >= 1 else { return }
    while passLoras.count < pass { passLoras.append([]) }
    if !passLoras[pass - 1].contains(where: { $0.file == lora.file }) { passLoras[pass - 1].append(lora) }
  }

  /// Adds a LoRA to every pass; one already there stays as it is.
  mutating func addToAll(_ lora: AllPassLoRA) {
    if !allLoras.contains(where: { $0.file == lora.file }) { allLoras.append(lora) }
  }

  mutating func removeFromAll(file: String) { allLoras.removeAll { $0.file == file } }

  mutating func remove(file: String, fromPass pass: Int) {
    guard passLoras.indices.contains(pass - 1) else { return }
    passLoras[pass - 1].removeAll { $0.file == file }
  }

  /// A first run, or a project without a state.
  static func initial() -> BatchPlusSession { BatchPlusSession() }

  /// The increments as the builder wants them. `invalid` holds the ids of the boxes that are not valid. With "auto"
  /// shift Draw Things ignores the shift, so its increment does not count.
  func batch(shiftIsAuto: Bool) -> (batch: ParameterBatch, invalid: Set<String>) {
    var result = ParameterBatch(count: min(max(count, Self.passRange.lowerBound), Self.passRange.upperBound), fixedSeed: fixedSeed)
    var invalid: Set<String> = []
    result.samplers = Array(samplers.prefix(result.count))
    result.schedulers = Array(schedulers.prefix(result.count))
    // The trigger words, and which LoRAs the server has, are the tab's to know (`BatchPlusState.resolved`).
    result.passLoras = passLoras.prefix(result.count).map { pass in
      pass.map { ParameterBatch.ChosenLoRA(file: $0.file, weight: $0.weight) }
    }
    for (id, text) in increments {
      let key = BatchPlusKey(rawValue: id)
      if id.hasPrefix("lora:") || key != nil {
        switch IncrementParse.parse(text, integer: key?.isInteger ?? false) {
        case .failure: invalid.insert(id)
        case .success(let value):
          guard let value else { continue }
          if let key {
            if key == .shift, shiftIsAuto { continue }
            result.increments[key] = value
          } else {
            result.loraIncrements[String(id.dropFirst(5))] = value
          }
        }
      }
    }
    return (result, invalid)
  }
}

/// The session in `state.json` in the folder the app gives the plug-in for the open project; `UserDefaults` before the
/// app sends the first `project` message (and as the state to adopt for the first project ever).
struct BatchPlusStore {
  static let key = "com.exiztenz.dthub.batchplus.state.v1"
  static let fileName = "state.json"

  var defaults: UserDefaults = .standard
  var key: String = BatchPlusStore.key
  var folder: URL?

  private var fileURL: URL? { folder?.appendingPathComponent(Self.fileName) }

  private func write(_ data: Data) {
    if let fileURL {
      try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? data.write(to: fileURL, options: .atomic)
    } else {
      defaults.set(data, forKey: key)
    }
  }

  private func read() -> Data? {
    if let fileURL { return try? Data(contentsOf: fileURL) }
    return defaults.data(forKey: key)
  }

  /// The first project ever takes the state the tab had before projects: written to the file, only if there is none.
  func adoptLegacy() {
    guard let fileURL, !FileManager.default.fileExists(atPath: fileURL.path), let data = defaults.data(forKey: key) else {
      return
    }
    write(data)
  }

  func save(_ session: BatchPlusSession) {
    guard let data = try? JSONEncoder().encode(session) else { return }
    write(data)
  }

  /// Nil when there is none or it cannot be read; the number of passes is brought into its range.
  func load() -> BatchPlusSession? {
    guard let data = read(), var session = try? JSONDecoder().decode(BatchPlusSession.self, from: data) else { return nil }
    session.count = min(max(session.count, BatchPlusSession.passRange.lowerBound), BatchPlusSession.passRange.upperBound)
    return session
  }
}
