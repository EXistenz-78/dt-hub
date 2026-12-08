import AppKit
import DTBridge
import HubCore
import HubKit
import Observation

/// App-level wiring of the Draw Things link (spec §5): settings, the Keychain secret, the
/// connection monitor and the model selection. It starts checking the server when it is
/// created and keeps doing so for the life of the app, whatever windows are open.
@MainActor
@Observable
final class DrawThingsConnection {
  let monitor = ConnectionMonitor()
  let selection = ModelSelection()
  /// The gRPCServerCLI DT Hub starts in "managed" mode (spec §5).
  let managedServer = ManagedServer()
  private(set) var settings: ConnectionSettings
  private(set) var managed: ManagedServerSettings
  /// The version of the gRPCServerCLI DT Hub starts and whether a newer one is out (checked at launch and on demand).
  private(set) var serverVersion = ServerVersionInfo.idle
  /// DT+: the server is the Draw Things app with Bridge Mode on, so the cloud can run every model of Draw Things' lists,
  /// downloaded or not. Set by hand (the server does not say it); remembered. Only with the app's server: the server
  /// DT Hub starts has no Bridge Mode.
  private(set) var dtPlus = UserDefaults.standard.bool(forKey: DrawThingsConnection.dtPlusKey)
  static let dtPlusKey = "drawThings.dtPlus"
  var canUseDTPlus: Bool { managed.mode != .managed }

  /// The compute-unit estimate of a request and the limit per RUN (the CU meter, next to DT+).
  @ObservationIgnored let computeUnits: any ComputeUnitsProviding = DTComputeUnits()
  /// The limit per RUN: Draw Things' default, or the policy the cloud announced; read when DT+ is on.
  private(set) var cuLimits = CULimits.standard

  func refreshCULimits() async {
    cuLimits = await computeUnits.limits()
  }

  func setDTPlus(_ on: Bool) async {
    guard on != dtPlus else { return }
    dtPlus = on
    UserDefaults.standard.set(on, forKey: Self.dtPlusKey)
    await monitor.replaceBackend(makeBackend())
  }

  /// True when the last Apply could not save the shared secret in the Keychain.
  private(set) var secretSaveFailed = false

  @ObservationIgnored private let settingsStore = ConnectionSettingsStore()
  @ObservationIgnored private let managedStore = ManagedServerSettingsStore()
  @ObservationIgnored private let secretStore: any SecretStore = KeychainSecretStore()
  @ObservationIgnored private var loop: Task<Void, Never>?
  /// The memory of the Mac while a run goes on (the meter under the progress bar). The server DT Hub starts is read by
  /// its pid; Draw Things (attach mode) is found by name.
  @ObservationIgnored private(set) var memory: MemoryMonitor!
  /// True while an image is being made or about to be (set by the app): the image model is
  /// never released then, whatever the language model asks.
  @ObservationIgnored var isImageWorkActive: @MainActor () -> Bool = { false }

  init() {
    settings = settingsStore.load()
    managed = managedStore.load()
    memory = MemoryMonitor(serverPid: { [unowned self] in
      guard managed.mode == .managed, case .running(let pid) = managedServer.state else { return nil }
      return pid
    })
    // Quitting stops the managed server whichever windows are open: this object lives as long
    // as the app, a window's view does not.
    NotificationCenter.default.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { [managedServer] _ in
      MainActor.assumeIsolated { managedServer.terminateNow() }
    }
    Task { await refreshServerVersion() }
    loop = Task {
      // Managed mode: the server starts with the app (spec §5), after DT Hub has looked into the models folder itself:
      // that is when macOS asks for the permission, and the server DT Hub starts works under it.
      if managed.mode == .managed {
        await checkModelsFolderAccess()
        await startManagedServer(managed)
      }
      await monitor.replaceBackend(makeBackend())
      await monitor.run()
    }
  }

  /// What the last preparation of the `DTH_` files could not read or write.
  @ObservationIgnored private var cardsReport = DTHImportReport()
  @ObservationIgnored private var cardsAlertShown = false

  /// The server reads only the `DTH_` files of its folder, so they are made before it starts (once per folder: later
  /// launches leave them, and the Draw Things files, alone).
  private func startManagedServer(_ settings: ManagedServerSettings) async {
    let folder = settings.modelsFolder.trimmingCharacters(in: .whitespacesAndNewlines)
    if !folder.isEmpty {
      let sources = cardSources(URL(fileURLWithPath: folder, isDirectory: true))
      cardsReport = await Task.detached { DTHImport.createIfMissing(sources) }.value
      reportCardProblems()
    }
    await managedServer.start(settings)
  }

  /// Where the cards of a models folder come from, at its first launch and at every Update.
  private func cardSources(_ folder: URL) -> DTHSources {
    DTHSources(
      folder: folder,
      appFolder: URL(fileURLWithPath: CLILocator.drawThingsAppModelsFolder(), isDirectory: true),
      supportFolder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("DT Hub", isDirectory: true))
  }

  /// The Update of the Models tab, for the server DT Hub starts.
  func updateCards(_ kind: DTHCardKind) async throws -> DTHUpdate.Outcome {
    guard let folder = localModelsFolder, let backend = makeBackend() as? DrawThingsBackend else {
      throw BackendError.unreachable("")
    }
    defer { Task { await backend.shutdown() } }
    let outcome = try await backend.updateCards(kind, sources: cardSources(folder))
    await monitor.refresh()
    return outcome
  }

  private func reportCardProblems() {
    let unsaved = DTHCardKind.allCases.filter { cardsReport.unsaved[$0] != nil }.map(\.fileName)
    let files = cardsReport.unreadable.map(\.path) + unsaved
    guard !files.isEmpty, !cardsAlertShown else { return }
    cardsAlertShown = true
    let alert = NSAlert()
    alert.messageText = String(localized: "alert.cards.title")
    alert.informativeText = String(format: String(localized: "alert.cards.text"), files.joined(separator: "\n"))
    alert.runModal()
  }

  /// True when macOS refused DT Hub the models folder (or a file in it): without it the server lists no LoRA name and
  /// no trigger word, or no model at all.
  private(set) var modelsFolderDenied = false
  @ObservationIgnored private var deniedAlertShown = false

  /// Reads the models folder and its `DTH_` files from DT Hub, off the main thread (macOS may be
  /// waiting for the user's answer). On a refusal, says so once and offers System Settings.
  func checkModelsFolderAccess() async {
    let folder = managed.modelsFolder.trimmingCharacters(in: .whitespacesAndNewlines)
    guard managed.mode == .managed, !folder.isEmpty else {
      modelsFolderDenied = false
      return
    }
    let access = await Task.detached { FolderAccess.accessIncludingModelFiles(of: folder) }.value
    modelsFolderDenied = access == .denied
    guard modelsFolderDenied, !deniedAlertShown else { return }
    deniedAlertShown = true
    let alert = NSAlert()
    alert.messageText = String(localized: "alert.modelsFolderDenied.title")
    alert.informativeText = String(localized: "alert.modelsFolderDenied.text")
    alert.addButton(withTitle: String(localized: "prefs.privacy.open"))
    alert.addButton(withTitle: String(localized: "alert.modelsFolderDenied.later"))
    if alert.runModal() == .alertFirstButtonReturn { PrivacySettingsLink.open() }
  }

  /// Looks at the program of the managed server (its sha256 against the releases on GitHub): one request, at launch,
  /// after Apply and when asked. Another mode has nothing to look at.
  func refreshServerVersion() async {
    guard managed.mode == .managed, !managed.usesBundledServer() else {
      serverVersion = .idle
      return
    }
    serverVersion = ServerVersionInfo(state: .checking, installed: serverVersion.installed, latest: serverVersion.latest)
    let defaults = UserDefaults.standard
    let remembered = defaults.string(forKey: "drawThings.serverVersion.hash").flatMap { hash in
      defaults.string(forKey: "drawThings.serverVersion.tag").map { (hash: hash, tag: $0) }
    }
    let result = await ServerVersionChecker.live.check(programAt: managed.effectiveBinaryPath(), remembered: remembered)
    guard managed.mode == .managed else { return }
    serverVersion = result.info
    if let hash = result.hash, let tag = result.info.installed {
      defaults.set(hash, forKey: "drawThings.serverVersion.hash")
      defaults.set(tag, forKey: "drawThings.serverVersion.tag")
    }
  }

  /// The saved shared secret, empty when there is none.
  func savedSecret() -> String {
    secretStore.read() ?? ""
  }

  /// What the header dot shows: yellow while the managed server is starting (its first moments,
  /// until it answers: spec §7), whatever the monitor says meanwhile; after that a server that
  /// does not answer is red, with the reason.
  var indicator: ConnectionStatus {
    if releasedForLanguageModel { return .connecting }
    if managed.mode == .managed, managedServer.isStarting, monitor.status != .connected { return .connecting }
    return monitor.indicator
  }

  /// What to say when the server answers but lists no model: with "Model browsing" off (a
  /// server of the Draw Things app), or, for the server DT Hub starts (which always has
  /// it on), with no model file in the chosen folder.
  var noModelsText: String {
    managed.mode == .managed
      ? String(localized: "server.noModels") : String(localized: "header.model.browsingDisabled")
  }

  /// True while the managed server is stopped on purpose, to leave the memory to the language
  /// model (spec §9): it starts again as soon as the model has answered, or at the next RUN.
  private(set) var releasedForLanguageModel = false
  /// True while the server is being started again: whoever else wants it back waits for that start.
  private var isBringingServerBack = false
  /// Bumped at every release, so a start that was under way when the server was parked again gives up.
  private var releases = 0

  /// Why RUN cannot start now; nil when it can. A server parked for the language model is no
  /// reason: RUN brings it back.
  var runBlocker: RunBlocker? {
    if releasedForLanguageModel, selection.selectedFile != nil { return nil }
    return RunAvailability.blocker(
      connection: monitor.status, selectedModel: selection.selectedFile, catalog: monitor.catalog)
  }

  /// Stops the managed server so the language model has the room. Only the server DT Hub
  /// started can be stopped: Draw Things has no call to unload a model from another one.
  func releaseImageModel() async {
    guard managed.mode == .managed, managedServer.isRunning, !isImageWorkActive() else { return }
    // Marked first: a RUN pressed while the server is leaving must wait for it to come back.
    releasedForLanguageModel = true
    releases += 1
    await managedServer.stopAndWait()
  }

  /// Brings the managed server back when it was released, and waits until it answers (the
  /// image model loads again, which takes time). It gives up when the server cannot start
  /// (the banner says why) or when the wait is cancelled (Stop).
  func ensureServerForRun() async {
    while isBringingServerBack {
      if Task.isCancelled { return }
      try? await Task.sleep(for: .milliseconds(100))
    }
    guard releasedForLanguageModel else { return }
    isBringingServerBack = true
    let release = releases
    defer {
      isBringingServerBack = false
      if release == releases { releasedForLanguageModel = false }
    }
    // The mode was changed while the server was parked: there is nothing to bring back.
    guard managed.mode == .managed else { return }
    await startManagedServer(managed)
    for _ in 0..<300 {
      if Task.isCancelled || release != releases { return }
      switch managedServer.state {
      case .failedToStart, .exitedUnexpectedly: return
      case .stopped, .running: break
      }
      await monitor.refresh()
      if monitor.status == .connected { return }
      try? await Task.sleep(for: .seconds(1))
    }
  }

  /// Starts the managed server again (after it ended or failed).
  func restartManagedServer() async {
    guard managed.mode == .managed else { return }
    releasedForLanguageModel = false
    await startManagedServer(managed)
  }

  /// The mode a click on the status dot would switch to.
  var otherServerMode: ServerMode { managed.mode == .managed ? .attach : .managed }

  /// Whether the other server can be switched to: its settings must be valid.
  var canSwitchServer: Bool {
    otherServerMode == .managed
      ? { var other = managed; other.mode = .managed; return other.validationError() == nil }()
      : settings.validationError == nil
  }

  /// Switches between the server DT Hub starts and the one that is already running, with the settings of Preferences.
  func switchServer() async {
    guard canSwitchServer else { return }
    var other = managed
    other.mode = otherServerMode
    await apply(settings, secret: savedSecret(), managed: other)
  }

  /// Saves the settings and the secret, starts or stops the managed server, then reconnects.
  func apply(_ newSettings: ConnectionSettings, secret: String, managed newManaged: ManagedServerSettings) async {
    settings = newSettings
    settingsStore.save(newSettings)
    // Applying starts or stops the server itself: nothing stays parked.
    releasedForLanguageModel = false
    managed = newManaged
    managedStore.save(newManaged)
    if newManaged.mode == .managed {
      await checkModelsFolderAccess()
      await startManagedServer(newManaged)
    } else {
      await managedServer.stopAndWait()
    }
    do {
      try secretStore.write(secret)
      secretSaveFailed = false
    } catch {
      secretSaveFailed = true
    }
    await monitor.replaceBackend(makeBackend())
    await refreshServerVersion()
  }

  /// Managed mode talks to its own server: this Mac, its port, TLS, no shared secret (the
  /// server is started without one, and listens on this Mac only).
  private var effectiveSettings: ConnectionSettings {
    managed.mode == .managed ? ConnectionSettings(host: "127.0.0.1", port: managed.port, useTLS: true) : settings
  }

  private func makeBackend() -> (any GenerationBackend)? {
    let effective = effectiveSettings
    guard effective.validationError == nil else { return nil }
    return DrawThingsBackend(
      host: effective.trimmedHost, port: effective.port, useTLS: effective.useTLS,
      sharedSecret: managed.mode == .managed ? nil : secretStore.read(), includeRemoteModels: dtPlus && canUseDTPlus,
      localCards: localCards, wantsFloat: { OutputSettingsStore().savesFloatTIFF() })
  }

  /// The server's models folder when it is on this Mac and known: the server DT Hub starts. Nil for any other.
  var localModelsFolder: URL? {
    guard managed.mode == .managed else { return nil }
    let folder = managed.modelsFolder.trimmingCharacters(in: .whitespacesAndNewlines)
    return folder.isEmpty ? nil : URL(fileURLWithPath: folder, isDirectory: true)
  }

  /// The `DTH_` cards of the server DT Hub starts; nil for a server someone else runs, and with DT+.
  private var localCards: LocalCards? {
    localModelsFolder.map { LocalCards(folder: $0, unsaved: cardsReport.unsaved) }
  }
}
