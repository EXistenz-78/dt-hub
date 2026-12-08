import DTHubPluginKit
import Foundation

/// What the tab shows and edits: the remembered session (per project), the parameters the app last sent, and what is
/// being sent.
@MainActor
final class BatchPlusState: ObservableObject {
  private var store: BatchPlusStore
  /// True while a project's state is being read into the tab: the changes that causes are not written back.
  private var isRestoring = false

  @Published var session: BatchPlusSession {
    didSet {
      // Only when something is in excess: writing `session` here runs this observer again.
      if session.hasTooManySamplers { session.trimSamplers() }
      persist()
    }
  }
  /// The Generation tab's parameters from the last `context`; nil before the first one, or from an app that does
  /// not send them.
  @Published var parameters: DTHubParameters?
  @Published var modelName: String?
  @Published var contextArrived = false
  /// The family of the chosen model; nil when the app does not say.
  @Published private(set) var family: String?
  /// The LoRAs of the server as the app sends them; nil from an app that does not.
  @Published private(set) var loraCatalog: [DTHubCatalogLoRA]?
  /// The LoRAs a pass can take, and the same by file.
  @Published private(set) var availableLoRAs: [DTHubCatalogLoRA] = []
  private var availableByFile: [String: DTHubCatalogLoRA] = [:]
  /// Whether the app lets a pass set the scheduler.
  @Published private(set) var schedulerSupported = false
  /// False when the server is not DT Hub's own (it ignores the scheduler); nil when the app does not say.
  @Published private(set) var customServer: Bool?
  @Published var active = false
  @Published var status = ""
  @Published var isSending = false

  init(store: BatchPlusStore = BatchPlusStore()) {
    self.store = store
    session = store.load() ?? .initial()
  }

  /// The `context` message: the model and the parameters as they are now.
  func apply(context data: Data) {
    guard let context = try? JSONDecoder().decode(DTHubContext.self, from: data) else { return }
    modelName = context.model
    parameters = context.parameters
    contextArrived = true
    family = context.family
    loraCatalog = context.loraCatalog
    listLoRAs()
    schedulerSupported = context.schedulerField == true
    customServer = context.customServer
  }

  /// The app opened a project: its state, or the initial one (`adoptLegacy`: the first project ever takes the state the
  /// tab had before projects).
  func switchProject(folder: URL, adoptLegacy: Bool) {
    store.folder = folder
    if adoptLegacy { store.adoptLegacy() }
    isRestoring = true
    session = store.load() ?? .initial()
    isRestoring = false
  }

  private func persist() {
    guard !isRestoring else { return }
    store.save(session)
  }

  // MARK: What the series would be

  /// The values the series starts from, from the tab's parameters.
  var base: BatchBase? {
    guard let p = parameters else { return nil }
    return BatchBase(
      steps: p.steps, guidanceScale: p.guidanceScale, shift: p.shift, cfgZeroInitSteps: p.cfgZeroInitSteps, seed: p.seed, sampler: p.sampler,
      scheduler: p.scheduler, loras: (p.loras ?? []).map { BatchBase.LoRA(file: $0.file, weight: $0.weight) })
  }

  var shiftIsAuto: Bool { parameters?.resolutionDependentShift == true }
  /// The series as it would go: without what this app, or the chosen model, cannot take.
  var resolved: (batch: ParameterBatch, invalid: Set<String>) {
    var (batch, invalid) = session.batch(shiftIsAuto: shiftIsAuto)
    if !schedulerSupported { batch.schedulers = [] }
    func chosen(_ file: String, _ weight: Double) -> ParameterBatch.ChosenLoRA? {
      availableByFile[file].map { ParameterBatch.ChosenLoRA(file: file, weight: weight, trigger: $0.trigger) }
    }
    let own = batch.passLoras.map { pass in pass.compactMap { chosen($0.file, $0.weight) } }
    var loraVaries = own.contains { !$0.isEmpty }
    // The LoRAs of every pass, with the weight of each one; the choice of a pass wins over them.
    var passes = Array(repeating: [ParameterBatch.ChosenLoRA](), count: batch.count)
    for lora in session.allLoras where isAvailable(lora.file) {
      var increment = 0.0
      switch IncrementParse.parse(lora.increment, integer: false) {
      case .failure: invalid.insert("all:\(lora.file)")
      case .success(let value): increment = value ?? 0
      }
      if increment != 0 { loraVaries = true }
      let range = weightRange(of: lora.file)
      let weights = BatchPlusMath.values(base: lora.weight, increment: increment, count: batch.count)
      for (k, weight) in weights.enumerated() {
        if let entry = chosen(lora.file, min(max(weight, range.lowerBound), range.upperBound)) { passes[k].append(entry) }
      }
    }
    for (k, pass) in own.enumerated() where k < passes.count {
      for lora in pass {
        if let index = passes[k].firstIndex(where: { $0.file == lora.file }) {
          passes[k][index] = lora
        } else {
          passes[k].append(lora)
        }
      }
    }
    batch.passLoras = passes
    batch.loraVaries = loraVaries
    return (batch, invalid)
  }

  // MARK: LoRAs and schedulers

  /// The families whose LoRAs a model family also runs. The same exception the app has
  /// (`Packages/Sources/HubKit/Catalog/LoRAFamilies.swift`): keep the two in step.
  private static let borrowedFamilies: [String: Set<String>] = ["ming_image": ["z_image"]]

  var hasLoRACatalog: Bool { loraCatalog != nil }

  /// The list of `availableLoRAs`, made once for each context: the tab asks for it at every redraw.
  private func listLoRAs() {
    availableLoRAs = Self.offered(loraCatalog ?? [], to: family)
    availableByFile = Dictionary(availableLoRAs.map { ($0.file, $0) }, uniquingKeysWith: { first, _ in first })
  }

  /// The LoRAs of the model's family, then those of unknown family, each group by name; all of them when the model's
  /// family is unknown.
  private static func offered(_ catalog: [DTHubCatalogLoRA], to family: String?) -> [DTHubCatalogLoRA] {
    let all = catalog.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    guard let family else { return all }
    let runs = borrowedFamilies[family, default: []].union([family])
    return all.filter { $0.family.map(runs.contains) == true } + all.filter { $0.family == nil }
  }

  func isAvailable(_ file: String) -> Bool { availableByFile[file] != nil }

  /// Adds a LoRA of the list to a pass (from 1), with the weight the list gives it.
  func addLoRA(_ file: String, toPass pass: Int) {
    guard let lora = availableLoRAs.first(where: { $0.file == file }) else { return }
    session.add(PassLoRA(file: file, weight: lora.weight), toPass: pass)
  }

  /// The weights a LoRA can have: the user's limits where there are some, else the app's.
  func weightRange(of file: String) -> ClosedRange<Double> {
    let lora = loraCatalog?.first { $0.file == file }
    let low = max(lora?.minWeight ?? -9, -9)
    let high = min(lora?.maxWeight ?? 9, 9)
    return low <= high ? low...high : -9...9
  }

  /// Adds a LoRA of the list to every pass, with the weight the list gives it.
  func addLoRAToAll(_ file: String) {
    guard let lora = availableByFile[file] else { return }
    session.addToAll(AllPassLoRA(file: file, weight: lora.weight))
  }

  /// The first pass's weight of a LoRA of every pass, typed (as `typeWeight`).
  func typeAllWeight(_ text: String, of file: String) {
    guard let weight = Self.readWeight(text), let index = session.allLoras.firstIndex(where: { $0.file == file }) else {
      return
    }
    let range = weightRange(of: file)
    session.allLoras[index].weight = min(max(weight, range.lowerBound), range.upperBound)
  }

  /// The increment of a LoRA of every pass, as typed.
  func setIncrement(_ text: String, ofAll file: String) {
    guard let index = session.allLoras.firstIndex(where: { $0.file == file }) else { return }
    session.allLoras[index].increment = text
  }

  /// What is being typed in a weight field: written as soon as it reads as a number (comma or point), so the series
  /// sent is the one on screen; text that is not a number yet changes nothing.
  func typeWeight(_ text: String, of file: String, pass: Int) {
    guard let weight = Self.readWeight(text) else { return }
    setWeight(weight, of: file, pass: pass)
  }

  private static func readWeight(_ text: String) -> Double? {
    let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: ",", with: ".")
      .replacingOccurrences(of: "\u{2212}", with: "-")
    return Double(cleaned).flatMap { $0.isFinite ? $0 : nil }
  }

  /// A weight as its field shows it.
  static func weightText(_ weight: Double) -> String { String(format: "%g", weight) }

  /// The weight of a LoRA of a pass (from 1), kept within its range.
  func setWeight(_ weight: Double, of file: String, pass: Int) {
    guard weight.isFinite, session.passLoras.indices.contains(pass - 1),
      let index = session.passLoras[pass - 1].firstIndex(where: { $0.file == file })
    else { return }
    let range = weightRange(of: file)
    session.passLoras[pass - 1][index].weight = min(max(weight, range.lowerBound), range.upperBound)
  }

  /// Why a chosen scheduler would be ignored: the server (every pass), or the passes (from 1) whose sampler keeps its
  /// own schedule. The sampler's own (0) is never "ignored".
  var ignoredSchedulerPasses: (server: Bool, substep: [Int]) {
    let batch = resolved.batch
    let chosen = batch.schedulers.enumerated().filter { $0.element != 0 }.map(\.offset)
    guard !chosen.isEmpty else { return (false, []) }
    let substep = chosen.filter { k in
      let sampler = k < batch.samplers.count ? batch.samplers[k] : parameters?.sampler
      return sampler.map(SamplerNames.isSubstep) == true
    }
    return (customServer == false, substep.map { $0 + 1 })
  }
  /// The seed of the shuffle: the preview shows what will be sent, and a new one is drawn after each send, when the pairing
  /// changes and on "shuffle again".
  @Published private(set) var shuffleSeed = UInt64.random(in: 0...UInt64.max)

  func reshuffle() { shuffleSeed = UInt64.random(in: 0...UInt64.max) }

  /// The prompts the text makes, one per pass (one only when the text has no list, and then it cannot be sent).
  var promptItems: [String] {
    PromptTemplate.prompts(from: session.promptText, pairing: session.pairing, seed: shuffleSeed)
  }

  /// How many passes the prompt text makes (0 without a list).
  var promptPasses: Int {
    PromptTemplate.lists(session.promptText).isEmpty
      ? 0 : PromptTemplate.passCount(session.promptText, pairing: session.pairing)
  }

  var hasTooManyCombinations: Bool {
    session.pairing == .combinations && promptPasses > PromptTemplate.maxCombinations
  }

  /// Why the button is off, in words; nil when the series can go.
  func blocker(italian: Bool = L.systemIsItalian) -> String? {
    switch session.mode {
    case .parameters:
      guard base != nil else { return L.text(contextArrived ? .needsNewApp : .noParameters, italian: italian) }
      let (batch, invalid) = resolved
      if !invalid.isEmpty { return L.text(.invalidIncrement, italian: italian) }
      if batch.increments.isEmpty, batch.loraIncrements.isEmpty, batch.samplers.isEmpty, batch.schedulers.isEmpty,
        !batch.loraVaries
      { return L.text(.noIncrements, italian: italian) }
      return nil
    case .prompts:
      if hasTooManyCombinations {
        return L.format(.tooManyCombinations, PromptTemplate.maxCombinations, italian: italian)
      }
      return promptPasses < 2 ? L.text(.promptsFew, italian: italian) : nil
    }
  }

  /// The `pipeline` to send, or nil when `blocker` says no.
  func pipeline(italian: Bool = L.systemIsItalian) -> [String: Any]? {
    guard blocker(italian: italian) == nil else { return nil }
    switch session.mode {
    case .parameters:
      guard let base else { return nil }
      return BatchPlusBuilder.pipeline(resolved.batch, from: base, italian: italian)
    case .prompts:
      return BatchPlusBuilder.pipeline(
        prompts: promptItems, fixedSeed: session.fixedSeed, seed: parameters?.seed, italian: italian)
    }
  }

  /// The line under the button for the app's answer to `contribute`.
  static func describe(_ answer: [String: Any]?, italian: Bool) -> String {
    guard let answer else { return L.text(.notAnswered, italian: italian) }
    if answer["type"] as? String == "error" { return answer["text"] as? String ?? L.text(.notAnswered, italian: italian) }
    let conflicts = answer["conflicts"] as? Int ?? 0
    return conflicts > 0 ? L.format(.sentWithConflicts, conflicts, italian: italian) : L.text(.sent, italian: italian)
  }
}
