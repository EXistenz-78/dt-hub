import Foundation
import HubKit
import Observation

/// One line of the plug-in list.
public struct PluginEntry: Identifiable, Equatable, Sendable {
  public enum State: Equatable, Sendable {
    /// Installed, turned off.
    case off
    /// Turned on but not loaded yet: it loads at the next launch.
    case loadsAtNextLaunch
    /// Turned on, but plug-ins were skipped at this launch (⌥ held).
    case skipped
    case loaded
    case failed(PluginError)
  }

  public let id: String
  public let url: URL
  public let name: String
  /// The version in the folder.
  public var version: String
  /// The version of the code that is running (nil unless loaded); it differs from `version` after an
  /// update that takes effect at the next launch.
  public var runningVersion: String?
  public var state: State
  /// Whether it counts for the work in hand (the header menu); only a loaded plug-in can be.
  public var isActive: Bool
  public var manifest: PluginManifest?
}

/// A line a plug-in asked the app to show.
public struct PluginNoticeItem: Identifiable, Equatable, Sendable {
  public let id = UUID()
  public let pluginID: String
  public let pluginName: String
  public let text: String
  public let isError: Bool
}

/// What the user is about to install.
public struct PluginInstallOffer: Equatable, Sendable {
  public let source: URL
  public let info: PluginBundleInfo
  /// The version that will be replaced, if the plug-in is installed already.
  public let replacing: String?
}

/// The plug-ins of the app: what is installed, turned on, loaded and active (plug-in design §4, §5).
@MainActor
@Observable
public final class PluginRegistry: PluginHosting {
  public private(set) var entries: [PluginEntry] = []
  /// The banner's line; closing the banner clears it, not the history.
  public private(set) var latestNotice: PluginNoticeItem?
  /// Every notice received, newest first, 20 at most.
  public private(set) var notices: [PluginNoticeItem] = []
  /// A change (a plug-in turned on or off, installed, replaced or removed while loaded) waits for a restart.
  public private(set) var needsRestart = false
  public private(set) var family: String?
  /// Whether the chosen model is an edit or in-context one; nil when it is not known.
  public private(set) var isEditModel: Bool?
  public private(set) var model: String?

  /// What the active plug-ins contributed (teal fields, conflicts, the pipeline); the app sets its `target`.
  public let contributions = ContributionStore()
  /// Sets the weights of a LoRA (file, min, base, max) in the app's LoRA manager data; false when the server has no such
  /// LoRA. Set by the app.
  @ObservationIgnored public var setLoRAWeights: (@MainActor (String, Double?, Double?, Double?) -> Bool)?
  /// Changes the trigger word, category and turbo settings of a LoRA in the app's LoRA manager data; false when the server
  /// has no such LoRA. Set by the app; a plug-in learns it is there from `PluginContext.loraSettings`.
  @ObservationIgnored public var setLoRASettings: (@MainActor (String, LoRASettingsUpdate) -> Bool)?
  /// The Preset menu's store, where the presets a plug-in brings go; set by the app.
  @ObservationIgnored public var presetStore: PresetStore?
  /// Answers a plug-in's question to the language model (`llm` message); nil = no language model. `modelName` is the
  /// model of the models folder the plug-in asks for; nil = the one chosen in the settings.
  @ObservationIgnored public var askLanguageModel:
    (@MainActor (_ prompt: String, _ images: [URL], _ options: LanguageModelOptions, _ modelName: String?, _ history: [LanguageModelTurn]) async throws
      -> String)?
  /// The path of the Control tab's start image, when there is one; read whenever a context is sent.
  @ObservationIgnored public var startImagePath: (@MainActor () -> String?)?
  /// Where the start image sits in the canvas (the framing of the Control tab); nil without a start image.
  @ObservationIgnored public var startImageWindow: (@MainActor () -> PluginImageWindow?)?
  /// The start image as the canvas has it (cut, zoomed, turned), a PNG; nil without a start image. Read whenever a context
  /// is sent.
  @ObservationIgnored public var startImageFramedPath: (@MainActor () -> String?)?
  /// The file of the newest result of the project, for `lastResult` in the context.
  @ObservationIgnored public var lastResultPath: (@MainActor () -> String?)?
  /// The paths of the Moodboard pictures that are on; read whenever a context is sent.
  @ObservationIgnored public var moodboardPaths: (@MainActor () -> [String])?
  /// The language models of the models folder; read whenever a context is sent.
  @ObservationIgnored public var languageModels: (@MainActor () -> [PluginLanguageModel])?
  /// The Generation tab's prompt and negative prompt, as they are now; sent in the context when set.
  @ObservationIgnored public var currentPrompts: (@MainActor () -> (prompt: String, negativePrompt: String))?
  /// The guide for writing prompts for the family of the chosen model; nil when there is none.
  @ObservationIgnored public var promptGuide: (@MainActor () -> PluginPromptGuide?)?
  /// The strength of the start image as the Control tab shows it; nil without a start image.
  @ObservationIgnored public var startImageStrength: (@MainActor () -> Double?)?

  /// The open project and whether the first one's adoption of the old state is due; read when the plug-ins have loaded.
  @ObservationIgnored public var currentProject: (@MainActor () -> (Project, adoptLegacy: Bool)?)?

  @ObservationIgnored private let folder: PluginFolder
  @ObservationIgnored private let settings: PluginSettingsStore
  @ObservationIgnored private let loader: any PluginLoading
  @ObservationIgnored private let tempFolder: URL
  @ObservationIgnored private var loaded: [String: any LoadedPlugin] = [:]
  @ObservationIgnored private var skipPlugins = false
  @ObservationIgnored private var removedWhileLoaded = false
  /// The plug-ins that answered `unsupported` to `project`: told to the user once each, until the next launch.
  @ObservationIgnored private var notedWithoutProjectState: Set<String> = []

  public init(folder: PluginFolder, settings: PluginSettingsStore, loader: any PluginLoading, tempFolder: URL) {
    self.folder = folder
    self.settings = settings
    self.loader = loader
    self.tempFolder = tempFolder
  }

  /// Scans the folder and loads the plug-ins that are on (none when `skipping`, the ⌥ key at launch).
  public func start(skipping: Bool = false) {
    skipPlugins = skipping
    try? FileManager.default.createDirectory(at: tempFolder, withIntermediateDirectories: true)
    let enabled = settings.enabled()
    entries = folder.scan().map { slot in
      guard let info = slot.info else {
        return PluginEntry(
          id: Self.brokenID(slot.url), url: slot.url, name: slot.identifier, version: "",
          state: .failed(slot.error ?? .unreadable), isActive: false, manifest: nil)
      }
      var entry = PluginEntry(
        id: info.identifier, url: slot.url, name: info.name, version: info.version, state: .off, isActive: false,
        manifest: nil)
      guard enabled.contains(info.identifier) else { return entry }
      if skipping {
        entry.state = .skipped
        return entry
      }
      do {
        let plugin = try loader.load(slot.url, info: info, host: self)
        loaded[info.identifier] = plugin
        entry.state = .loaded
        entry.isActive = true
        entry.runningVersion = info.version
        entry.manifest = plugin.manifest
      } catch {
        entry.state = .failed((error as? PluginError) ?? .loadFailed(String(describing: error)))
      }
      return entry
    }
    for entry in entries where entry.isActive { send(PluginMessageType.bare(PluginMessageType.activate), to: entry.id) }
    updateRestartFlag()
    if let (project, adoptLegacy) = currentProject?() { projectChanged(project, adoptLegacy: adoptLegacy) }
  }

  /// The id of a row whose bundle could not be read: it cannot clash with a plug-in's identifier.
  nonisolated static func brokenID(_ url: URL) -> String { "broken:\(url.lastPathComponent)" }

  // MARK: Installing

  /// Reads the bundle the user chose and says what would happen; nothing is copied yet.
  public func offer(for source: URL) throws(PluginError) -> PluginInstallOffer {
    let info = try PluginBundleReader.read(source)
    let replacing = folder.installed(info.identifier)?.version
    if let replacing, !(PluginVersion(info.version) > PluginVersion(replacing)) {
      throw .notNewer(installed: replacing)
    }
    return PluginInstallOffer(source: source, info: info, replacing: replacing)
  }

  /// Copies the plug-in in (the user confirmed). A new plug-in is off; a replaced one keeps its switch
  /// and takes effect at the next launch.
  public func install(_ offer: PluginInstallOffer) throws(PluginError) {
    try folder.install(offer.source, info: offer.info)
    // A new plug-in is turned on by the install (the user just confirmed it); an update keeps the switch.
    if offer.replacing == nil {
      var enabled = settings.enabled()
      enabled.insert(offer.info.identifier)
      settings.save(enabled)
    }
    refreshEntries()
  }

  public func remove(_ identifier: String) throws(PluginError) {
    // A plug-in that is going away stops contributing now, not at the next launch.
    setActive(identifier, false)
    if entries.first(where: { $0.id == identifier })?.state == .loaded { removedWhileLoaded = true }
    if let row = entries.first(where: { $0.id == identifier }), identifier.hasPrefix("broken:") {
      try folder.remove(folderAt: row.url)
    } else {
      try folder.remove(identifier)
    }
    var enabled = settings.enabled()
    enabled.remove(identifier)
    settings.save(enabled)
    refreshEntries()
  }

  /// Turns a plug-in on or off. The code loads at the next launch (and stays loaded until then).
  public func setEnabled(_ identifier: String, _ isOn: Bool) {
    var enabled = settings.enabled()
    if isOn { enabled.insert(identifier) } else { enabled.remove(identifier) }
    settings.save(enabled)
    guard let index = entries.firstIndex(where: { $0.id == identifier }) else { return }
    if isOn {
      if entries[index].state == .off { entries[index].state = skipPlugins ? .skipped : .loadsAtNextLaunch }
    } else if entries[index].state != .loaded {
      entries[index].state = .off
    }
    // A plug-in already loaded stays loaded until the next launch, but it follows the switch for the job:
    // off takes its teal, its brackets and its pipeline and it stops contributing (plug-in design §7).
    if entries[index].state == .loaded { setActive(identifier, isOn) }
    updateRestartFlag()
  }

  /// Whether a plug-in is turned on in the settings.
  public func isEnabled(_ identifier: String) -> Bool { settings.enabled().contains(identifier) }

  /// Folder scan after an install or a removal, keeping what is loaded.
  private func refreshEntries() {
    let enabled = settings.enabled()
    let previous = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    entries = folder.scan().map { slot in
      guard let info = slot.info else {
        return PluginEntry(
          id: Self.brokenID(slot.url), url: slot.url, name: slot.identifier, version: "",
          state: .failed(slot.error ?? .unreadable), isActive: false, manifest: nil)
      }
      if let old = previous[info.identifier] {
        // What is loaded stays; a load that failed stays failed until the bundle changes.
        if old.state == .loaded {
          var kept = old
          kept.version = info.version
          return kept
        }
        if case .failed = old.state, old.url == slot.url, old.version == info.version { return old }
      }
      var entry = PluginEntry(
        id: info.identifier, url: slot.url, name: info.name, version: info.version, state: .off, isActive: false,
        manifest: nil)
      if enabled.contains(info.identifier) { entry.state = skipPlugins ? .skipped : .loadsAtNextLaunch }
      return entry
    }
    updateRestartFlag()
  }

  private func updateRestartFlag() {
    let enabled = settings.enabled()
    needsRestart =
      removedWhileLoaded
      || entries.contains { entry in
        switch entry.state {
        case .loadsAtNextLaunch: true
        case .loaded: !enabled.contains(entry.id) || entry.runningVersion != entry.version
        default: false
        }
      }
  }

  // MARK: Active plug-ins and tabs

  /// Puts a loaded plug-in in or out of the work in hand (the header menu).
  public func setActive(_ identifier: String, _ isActive: Bool) {
    guard let index = entries.firstIndex(where: { $0.id == identifier }), entries[index].state == .loaded,
      entries[index].isActive != isActive
    else { return }
    entries[index].isActive = isActive
    if !isActive { contributions.forget(identifier) }
    send(PluginMessageType.bare(isActive ? PluginMessageType.activate : PluginMessageType.deactivate), to: identifier)
    if isActive { sendContext(to: identifier) }
  }

  /// A plug-in works with the chosen model's family and, when it asks for an edit model, with the chosen model (the
  /// header menu greys it out otherwise).
  public func isCompatible(_ entry: PluginEntry) -> Bool {
    entry.manifest?.supports(family: family, isEditModel: isEditModel) ?? false
  }

  /// The tabs of the plug-ins that are loaded, active and compatible with the model's family.
  public var activeTabs: [WorkspaceTab] {
    entries.compactMap { entry in
      guard entry.state == .loaded, entry.isActive, isCompatible(entry), let manifest = entry.manifest else { return nil }
      return WorkspaceTab(id: "plugin.\(entry.id)", title: manifest.name, systemImage: manifest.symbol)
    }
  }

  /// The view controller of a plug-in's tab (an `NSViewController`).
  public func viewController(forTab tabID: String) -> AnyObject? {
    guard tabID.hasPrefix("plugin.") else { return nil }
    return loaded[String(tabID.dropFirst("plugin.".count))]?.viewController
  }

  // MARK: Messages

  /// The model or its parameters changed: active plug-ins hear about it.
  /// `isEditModel` is nil while the model is unknown.
  ///
  /// `catalogIsKnown` is false while the server gives no list of models (it is stopped, or was not reached yet). The
  /// model chosen before then still counts: an unknown model works with every plug-in, and stopping the server (to
  /// free the memory for the language model) would otherwise put the tab of every plug-in in the bar.
  public func updateContext(
    model: String?, family: String?, isEditModel: Bool? = nil, parameters: GenerationParameters,
    catalogIsKnown: Bool = true
  ) {
    if catalogIsKnown || model != nil {
      self.model = model
      self.family = family
      self.isEditModel = isEditModel
    }
    latestParameters = parameters
    sendContextToActivePlugins()
  }

  @ObservationIgnored private var latestParameters = GenerationParameters()
  /// The parameters as they are now. The context carries these when set, so a plug-in whose tab is opened after only
  /// a number changed does not get an old copy; without it, the last `updateContext` counts.
  @ObservationIgnored public var currentParameters: (@MainActor () -> GenerationParameters)?
  /// Whether the server in use is the custom one DT Hub brings (the managed, bundled server). Not set: the context leaves
  /// `customServer` out and a seamless step is never refused for the server.
  @ObservationIgnored public var customServer: (@MainActor () -> Bool)? {
    didSet { wireSeamless() }
  }

  private func wireSeamless() {
    contributions.seamlessProblem = { [weak self] family in
      guard let self, let customServer = self.customServer else { return nil }
      return SeamlessTile.problem(customServer: customServer(), family: family)
    }
  }
  /// The LoRAs of the server as the LoRA manager has them (the user's trigger words and weights); they go with every
  /// context as `loraCatalog`.
  @ObservationIgnored public var loraCatalog: (@MainActor () -> [CatalogLoRA])?

  /// Tells the active plug-ins where the app stands again, for what changed without the model or its parameters
  /// changing (a model added to the models folder, a start image): the app calls it when a plug-in's tab is shown.
  public func refreshContext() {
    sendContextToActivePlugins()
  }

  /// The context is the same for every plug-in: it is put together and encoded once (it reads the Family prompt from
  /// the disk and carries the whole LoRA catalog), then sent to each.
  private func sendContextToActivePlugins() {
    let active = entries.filter { $0.state == .loaded && $0.isActive }
    guard !active.isEmpty, let data = contextData() else { return }
    for entry in active { send(data, to: entry.id) }
  }

  private func sendContext(to identifier: String) {
    guard let data = contextData() else { return }
    send(data, to: identifier)
  }

  /// Where the app stands now, as the `context` message.
  private func contextData() -> Data? {
    let context = PluginContext(
      model: model, family: family, parameters: currentParameters?() ?? latestParameters, tempFolder: tempFolder.path,
      startImage: startImagePath?(), moodboard: moodboardPaths.flatMap { $0().nilIfEmpty },
      languageModels: languageModels?(), prompt: currentPrompts?().prompt, negativePrompt: currentPrompts?().negativePrompt,
      strength: startImageStrength?(), promptGuide: promptGuide?(),
      loraCatalog: loraCatalog?().map(PluginCatalogLoRA.init), startImageWindow: startImageWindow?(),
      lastResult: lastResultPath?().map { PluginLastResult(path: $0, name: URL(fileURLWithPath: $0).lastPathComponent) },
      startImageFramed: startImageFramedPath?(), loraSettings: setLoRASettings != nil ? true : nil,
      customServer: customServer?())
    return try? JSONEncoder().encode(context)
  }

  /// A timeout for the messages of the queue: a year, which is no limit (a run can last hours). What ends the wait is the answer, or
  /// the cancellation of the task that waits (Stop).
  public static let unbounded: Duration = .seconds(60 * 60 * 24 * 365)

  /// A message to a loaded plug-in, with its answer: nil when the plug-in is not loaded or does not answer within `timeout`.
  /// For the questions the app asks while a plug-in guides a pipeline (`session.next`).
  public func request(_ message: Data, to pluginID: String, timeout: Duration) async -> Data? {
    guard let plugin = loaded[pluginID] else { return nil }
    let once = RequestOnce()
    return await withTaskCancellationHandler {
      await withCheckedContinuation { continuation in
        once.arm(continuation)
        // The message goes out whether or not anybody is still waiting for the answer.
        Task { once.finish(await plugin.send(message, timeout: timeout)) }
        once.attach(
          timer: Task {
            try? await Task.sleep(for: timeout)
            once.finish(nil)
          })
      }
    } onCancel: {
      once.finish(nil)
    }
  }

  // MARK: Tools for agents

  /// A tool a plug-in offers that can be called now: the plug-in is loaded, active (header menu) and compatible with the
  /// model, and the tool itself fits the model's family.
  public struct AvailableTool: Equatable, Sendable {
    public let pluginID: String
    public let pluginName: String
    public let declaration: PluginToolDeclaration
  }

  /// Why a declared tool cannot be called now; nil when it can.
  public func unavailableReason(of tool: PluginToolDeclaration, in entry: PluginEntry) -> String? {
    switch entry.state {
    case .loaded: break
    case .failed: return "The plug-in failed to load."
    case .loadsAtNextLaunch: return "The plug-in loads at the next launch of DT Hub."
    default: return "The plug-in is off."
    }
    if !entry.isActive { return "The plug-in is not active for the job (header menu)." }
    if !isCompatible(entry) || !tool.supports(family: family) { return "Not compatible with the current model." }
    return nil
  }

  public var availableTools: [AvailableTool] {
    entries.flatMap { entry in
      (entry.manifest?.tools ?? []).compactMap { tool in
        unavailableReason(of: tool, in: entry) == nil
          ? AvailableTool(pluginID: entry.id, pluginName: entry.name, declaration: tool) : nil
      }
    }
  }

  /// Calls a tool of a plug-in for an agent (`tool.call`). `arguments` is a JSON object the caller already checked. The
  /// tool must be declared in the plug-in's manifest and available now; the answer is what the plug-in said, or why not.
  public func callTool(pluginID: String, tool: String, arguments: Data) async -> PluginToolOutcome {
    guard let entry = entries.first(where: { $0.id == pluginID }), let declaration = entry.manifest?.tool(named: tool) else {
      return .failure("The plug-in has no tool '\(tool)'.")
    }
    if let reason = unavailableReason(of: declaration, in: entry) { return .failure(reason) }
    let message = PluginToolCall(tool: tool, arguments: arguments).message()
    return .parse(await request(message, to: pluginID, timeout: declaration.effectiveTimeout))
  }

  /// A new folder inside the plug-ins' temp folder for the files of one guided pipeline (`session-<UUID>`).
  public func sessionFolder() -> URL {
    let url = tempFolder.appendingPathComponent("session-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// For looking at the pictures of the passes (the tiles of an enlargement): the session folders are not deleted. The app sets
  /// it from the `debug.keepGuidedSessionFiles` default; they are in the plug-ins' temp folder as `session-<UUID>`.
  @ObservationIgnored public var keepsSessionFolders = false

  /// Deletes a session folder (unless `keepsSessionFolders`); anything that is not inside the temp folder is left alone.
  public func removeSessionFolder(_ url: URL) {
    guard !keepsSessionFolders else { return }
    let root = tempFolder.standardizedFileURL.path + "/"
    guard url.standardizedFileURL.path.hasPrefix(root) else { return }
    try? FileManager.default.removeItem(at: url)
  }

  private func send(_ message: Data, to identifier: String) {
    guard let plugin = loaded[identifier] else { return }
    Task { _ = await plugin.send(message) }
  }

  /// A project was opened: every loaded plug-in, switched on for the job or not, is told, and given its folder in it.
  /// A plug-in that does not know the message keeps one state for all projects, and the user is told so once.
  public func projectChanged(_ project: Project, adoptLegacy: Bool) {
    for entry in entries where entry.state == .loaded {
      guard let plugin = loaded[entry.id] else { continue }
      let folder = project.pluginFolder(entry.id)
      try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      let message = PluginProject(name: project.name, folder: folder.path, adoptLegacy: adoptLegacy)
      guard let data = try? JSONEncoder().encode(message) else { continue }
      let (identifier, name) = (entry.id, entry.name)
      Task { [weak self] in
        guard let answer = await plugin.send(data), PluginMessageType.of(answer) == PluginMessageType.unsupported else { return }
        self?.noteWithoutProjectState(identifier, name: name)
      }
    }
  }

  private func noteWithoutProjectState(_ identifier: String, name: String) {
    guard notedWithoutProjectState.insert(identifier).inserted else { return }
    let italian = Locale.preferredLanguages.first?.hasPrefix("it") ?? false
    let item = PluginNoticeItem(
      pluginID: identifier, pluginName: name, text: Self.noProjectStateText(for: name, italian: italian), isError: false)
    latestNotice = item
    notices.insert(item, at: 0)
    if notices.count > 20 { notices.removeLast(notices.count - 20) }
  }

  /// The line shown for a plug-in that does not separate its state per project.
  nonisolated static func noProjectStateText(for name: String, italian: Bool) -> String {
    italian ? "Il plug-in \(name) non separa lo stato per progetto." : "The plug-in \(name) does not keep its state per project."
  }

  /// A line of the app itself, shown where the plug-ins' notices are.
  public func showNotice(_ text: String, from name: String, isError: Bool) {
    let item = PluginNoticeItem(pluginID: "app", pluginName: name, text: text, isError: isError)
    latestNotice = item
    notices.insert(item, at: 0)
    if notices.count > 20 { notices.removeLast(notices.count - 20) }
  }

  public func dismissNotice() { latestNotice = nil }

  /// The newest notice a plug-in sent.
  public func lastNotice(of identifier: String) -> PluginNoticeItem? {
    notices.first { $0.pluginID == identifier }
  }

  // MARK: PluginHosting

  public func receive(_ message: Data, from pluginID: String) async -> Data {
    switch PluginMessageType.of(message) {
    case PluginMessageType.contribute:
      return contribute(message, from: pluginID)
    case PluginMessageType.loraWeights:
      return changeLoRAWeights(message, from: pluginID)
    case PluginMessageType.loraSettings:
      return changeLoRASettings(message, from: pluginID)
    case PluginMessageType.presets:
      return addPresets(message, from: pluginID)
    case PluginMessageType.llm:
      return await askModel(message, from: pluginID)
    case PluginMessageType.notice:
      if let notice = try? JSONDecoder().decode(PluginNotice.self, from: message) {
        let name = entries.first { $0.id == pluginID }?.name ?? pluginID
        let item = PluginNoticeItem(pluginID: pluginID, pluginName: name, text: notice.text, isError: notice.isError)
        latestNotice = item
        notices.insert(item, at: 0)
        if notices.count > 20 { notices.removeLast(notices.count - 20) }
      }
      return PluginMessageType.bare(PluginMessageType.ok)
    default:
      return PluginMessageType.bare(PluginMessageType.unsupported)
    }
  }

  private func isActive(_ pluginID: String) -> Bool {
    entries.first { $0.id == pluginID }?.isActive ?? false
  }

  /// Only a plug-in that is on for this job contributes; the answer says how it went.
  private func contribute(_ message: Data, from pluginID: String) -> Data {
    guard isActive(pluginID) else { return PluginMessageType.failure("The plug-in is not active.") }
    guard let contribution = PluginContribution(message: message) else {
      return PluginMessageType.failure("The message is not a JSON object.")
    }
    let problems = contributions.receive(contribution, from: pluginID, family: family)
    var answer: [String: Any] = ["type": PluginMessageType.ok, "conflicts": contributions.conflicts.count]
    if !problems.isEmpty { answer["problems"] = problems }
    return (try? JSONSerialization.data(withJSONObject: answer)) ?? PluginMessageType.bare(PluginMessageType.ok)
  }

  /// `{"type":"loraWeights","file":…,"min":…,"base":…,"max":…}`: the user's weights for one LoRA.
  private func changeLoRAWeights(_ message: Data, from pluginID: String) -> Data {
    guard isActive(pluginID) else { return PluginMessageType.failure("The plug-in is not active.") }
    guard let object = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any],
      let file = object["file"] as? String, !file.isEmpty
    else { return PluginMessageType.failure("The message has no file.") }
    func number(_ key: String) -> Double? { (object[key] as? NSNumber).map(\.doubleValue) }
    guard setLoRAWeights?(file, number("min"), number("base"), number("max")) == true else {
      return PluginMessageType.failure("The LoRA is not on the server.")
    }
    refreshContext()
    return PluginMessageType.bare(PluginMessageType.ok)
  }

  /// `{"type":"loraSettings","file":…,"trigger":…,"category":…,"steps":…,"guidance":…,"shift":…}`: a key that is missing keeps
  /// the field, `null` clears it, a value sets it (a value of the wrong type keeps it).
  private func changeLoRASettings(_ message: Data, from pluginID: String) -> Data {
    guard isActive(pluginID) else { return PluginMessageType.failure("The plug-in is not active.") }
    guard let object = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any],
      let file = object["file"] as? String, !file.isEmpty
    else { return PluginMessageType.failure("The message has no file.") }
    func patch<V>(_ key: String, _ read: (Any) -> V?) -> LoRAPatch<V> {
      guard let raw = object[key] else { return .keep }
      if raw is NSNull { return .clear }
      return read(raw).map { .set($0) } ?? .keep
    }
    func text(_ raw: Any) -> String? { raw as? String }
    func number(_ raw: Any) -> Double? {
      guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
      return value.doubleValue
    }
    let update = LoRASettingsUpdate(
      trigger: patch("trigger", text), category: patch("category", text),
      steps: patch("steps") { number($0).flatMap { Int(exactly: $0.rounded()) } }, guidance: patch("guidance", number),
      shift: patch("shift", number))
    guard setLoRASettings?(file, update) == true else {
      return PluginMessageType.failure("The LoRA is not on the server.")
    }
    refreshContext()
    return PluginMessageType.bare(PluginMessageType.ok)
  }

  /// Presets for the Preset menu; a name already there is left alone, a name the file system does not take is
  /// refused. `{"type":"ok","added":n,"existing":m,"rejected":k}`.
  private func addPresets(_ message: Data, from pluginID: String) -> Data {
    guard isActive(pluginID) else { return PluginMessageType.failure("The plug-in is not active.") }
    guard let store = presetStore else { return PluginMessageType.failure("There is no preset store.") }
    guard let parsed = PluginPresets(message: message) else {
      return PluginMessageType.failure("The message has no presets list.")
    }
    let result = store.add(fromPlugin: parsed.presets)
    let answer: [String: Any] = [
      "type": PluginMessageType.ok, "added": result.added, "existing": result.existing, "rejected": result.rejected,
    ]
    return (try? JSONSerialization.data(withJSONObject: answer)) ?? PluginMessageType.bare(PluginMessageType.ok)
  }

  /// The earlier turns of a conversation in an `llm` message (`messages`: `[{"role":"user"|"assistant","text"}]`), oldest
  /// first. An entry with another role or without a text is skipped; without `messages` there are none.
  nonisolated static func turns(_ value: Any?) -> [LanguageModelTurn] {
    guard let list = value as? [Any] else { return [] }
    return list.compactMap { item in
      guard let entry = item as? [String: Any], let text = entry["text"] as? String,
        let role = (entry["role"] as? String).flatMap(LanguageModelTurn.Role.init(rawValue:))
      else { return nil }
      return LanguageModelTurn(role: role, text: text)
    }
  }

  /// `{"type":"llm","prompt":…,"images":[paths],"system":…,"model":name,"options":{…},"messages":[…]}` →
  /// `{"type":"llm","text":…}`.
  private func askModel(_ message: Data, from pluginID: String) async -> Data {
    guard isActive(pluginID) else { return PluginMessageType.failure("The plug-in is not active.") }
    guard let object = try? JSONSerialization.jsonObject(with: message) as? [String: Any],
      let prompt = object["prompt"] as? String, !prompt.isEmpty
    else { return PluginMessageType.failure("The message has no prompt.") }
    guard let ask = askLanguageModel else { return PluginMessageType.failure("There is no language model.") }
    let images = (object["images"] as? [String] ?? []).map { URL(fileURLWithPath: $0) }
    let options = LanguageModelOptions(message: object)
    let modelName = (object["model"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    do {
      let text = try await ask(prompt, images, options, modelName, Self.turns(object["messages"]))
      return (try? JSONSerialization.data(withJSONObject: ["type": PluginMessageType.llm, "text": text]))
        ?? PluginMessageType.failure("The answer could not be sent.")
    } catch let error as LanguageModelError {
      return PluginMessageType.failure(error.plainText)
    } catch {
      return PluginMessageType.failure(String(describing: error))
    }
  }
}

private extension Array {
  /// nil for an empty list: a key with nothing to say is left out of the context.
  var nilIfEmpty: [Element]? { isEmpty ? nil : self }
}

/// The answer to a `request`, handed over once: from the plug-in, from the timeout, or from the cancellation of whoever waits
/// (which can come before the wait has begun, or from another thread).
private final class RequestOnce: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Data?, Never>?
  private var result: Data??
  private var timer: Task<Void, Never>?

  func arm(_ continuation: CheckedContinuation<Data?, Never>) {
    lock.lock()
    if let result {
      lock.unlock()
      continuation.resume(returning: result)
    } else {
      self.continuation = continuation
      lock.unlock()
    }
  }

  func attach(timer: Task<Void, Never>) {
    lock.lock()
    let done = result != nil
    if !done { self.timer = timer }
    lock.unlock()
    if done { timer.cancel() }
  }

  func finish(_ value: Data?) {
    lock.lock()
    guard result == nil else {
      lock.unlock()
      return
    }
    result = .some(value)
    let waiting = continuation
    continuation = nil
    let pending = timer
    timer = nil
    lock.unlock()
    pending?.cancel()
    waiting?.resume(returning: value)
  }
}
