import AppKit
import HubCore
import HubKit
import LLMBridge
import PluginHost
import SwiftUI

@main
struct DTHubApp: App {
  @State private var workspace = WorkspaceState(
    controlTab: WorkspaceTab(
      id: WorkspaceTab.controlID,
      title: String(localized: "tab.control"),
      systemImage: "photo.on.rectangle"),
    generationTab: WorkspaceTab(
      id: WorkspaceTab.generationID,
      title: String(localized: "tab.generation"),
      systemImage: "slider.horizontal.3"),
    modelsTab: WorkspaceTab(
      id: WorkspaceTab.modelsID,
      title: String(localized: "tab.models"),
      systemImage: "document.badge.gearshape.fill"))
  @State private var connection: DrawThingsConnection
  @State private var languageModel: LanguageModelManager
  @State private var generation: GenerationController
  @State private var download: LanguageModelDownloadController
  @State private var plugins: PluginRegistry
  @State private var projects: ProjectManager
  @State private var updates: UpdateController
  @State private var queueStore: QueueStore
  @State private var queueRunner: QueueRunner
  /// The snippets of the left drawer: the same in every project.
  @State private var snippets = SnippetStore(fileURL: SnippetStore.defaultFileURL)
  @State private var remote: RemoteControlModel
  @State private var canvasWindow = CanvasWindowState()
  @State private var onboarding = OnboardingState()

  init() {
    // Before any window exists: SwiftUI's own memory of the main window gets the frame this app kept.
    WindowFrameKeeper.preseedSystemFrame(key: WindowFrameKeeper.mainKey, minSize: WindowFrameKeeper.mainMinSize)
    // The prompts for Enhance/Generate Prompt: the base files in Data/DTHub, written if missing or old.
    PromptLibrary.live.install()
    let connection = DrawThingsConnection()
    // The user's own LoRA trigger words and weights: read now, written at every change (`loras.json`).
    let loraStore = LoRAOverridesStore(fileURL: LoRAOverridesStore.defaultFileURL)
    connection.monitor.loraOverrides = loraStore.load()
    connection.monitor.saveLoRAOverrides = { loraStore.save($0) }
    // The language model frees the managed server's memory when the settings ask for it, and gives it back once it
    // has answered.
    let languageModel = LanguageModelManager(
      service: MLXLanguageModelService(), releaseImageModel: { await connection.releaseImageModel() },
      restoreImageModel: { Task { await connection.ensureServerForRun() } },
      isImageModelBusy: { connection.isImageWorkActive() },
      launchServerApp: { await ServerAppLauncher.open($0) })
    // Control starts on an empty place of its own: the real state is read from the project that opens, and the state of
    // before projects stays where it is until the first project adopts it.
    let noProject = FileManager.default.temporaryDirectory.appendingPathComponent("DTHub-noproject", isDirectory: true)
    try? FileManager.default.removeItem(at: noProject)
    let control = ControlStore(
      storage: FileReferenceStorage(folder: noProject.appendingPathComponent("Control", isDirectory: true)),
      fileURL: noProject.appendingPathComponent("control.json"))
    let selection = DefaultsProjectSelection()
    let generation = GenerationController(
      connection: connection, languageModel: languageModel, control: control, restoringProject: selection.currentName())
    // The Generation tab's size follows a local edit that opens or closes; a session read back with the store is applied now.
    control.onLocalEditChange = { [weak generation] old, new in generation?.localEditChanged(from: old, to: new) }
    generation.applyLocalEditSize()
    // The queue follows the open project (its folder is set in `onOpen` below).
    let queueStore = QueueStore(folder: nil)
    let queueRunner = QueueRunner(
      store: queueStore, host: AppQueueHost(generation: generation, store: queueStore))
    generation.queueLink = (queueStore, queueRunner)
    _queueStore = State(initialValue: queueStore)
    _queueRunner = State(initialValue: queueRunner)
    // The language model never takes the image model's memory while an image is being made.
    connection.isImageWorkActive = { generation.session.isRunning || generation.isPreparing }
    _connection = State(initialValue: connection)
    _languageModel = State(initialValue: languageModel)
    _generation = State(initialValue: generation)
    _download = State(initialValue: LanguageModelDownloadController(downloader: HubLanguageModelDownloader()))
    // Plug-ins load now; holding ⌥ at launch loads none (plug-in design §5).
    let plugins = PluginRegistry(
      folder: PluginFolder(root: PluginFolder.defaultRoot),
      settings: PluginSettingsStore(fileURL: PluginSettingsStore.defaultFileURL), loader: BundlePluginLoader(),
      tempFolder: FileManager.default.temporaryDirectory.appendingPathComponent("DTHub-plugins", isDirectory: true))
    // The update check at launch: one request to GitHub, and nothing downloads without the user's confirmation.
    _updates = State(
      initialValue: UpdateController(
        checker: .live, installer: .live, replacer: .live, settings: UpdateSettings(),
        appVersion: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0",
        appURL: Bundle.main.bundleURL, appIdentifier: Bundle.main.bundleIdentifier ?? "",
        installedPlugins: {
          Dictionary(
            plugins.entries.filter { !$0.id.hasPrefix("broken:") && !$0.version.isEmpty }.map { ($0.id, $0.version) },
            uniquingKeysWith: { first, _ in first })
        },
        installPlugin: { try plugins.install(try plugins.offer(for: $0)) },
        workFolder: FileManager.default.temporaryDirectory.appendingPathComponent("DTHub-update", isDirectory: true),
        downloads: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]))
    // Contributions land on the Generation tab; a plug-in's question goes to the language model.
    generation.attach(plugins.contributions)
    // `defaults write com.exiztenz.DTHub debug.keepGuidedSessionFiles -bool YES` keeps the pictures of the passes of a pipeline a
    // plug-in guides (the tiles of an enlargement) to look at them; `defaults delete …` goes back to the clean-up.
    plugins.keepsSessionFolders = UserDefaults.standard.bool(forKey: "debug.keepGuidedSessionFiles")
    generation.guidedChannel = GuidedPluginChannel(
      request: { await plugins.request($0, to: $1, timeout: $2) }, sessionFolder: { plugins.sessionFolder() },
      removeSessionFolder: { plugins.removeSessionFolder($0) })
    plugins.presetStore = generation.presets
    generation.warn = { [weak plugins] text in
      plugins?.showNotice(text, from: String(localized: "tab.models"), isError: true)
    }
    plugins.askLanguageModel = { prompt, images, options, name, history in
      try await languageModel.respond(
        to: prompt, images: images, options: options, modelNamed: name, history: history)
    }
    plugins.currentParameters = { generation.parameters }
    plugins.setLoRAWeights = { file, low, base, high in
      guard let lora = LoRAOverrides.target(file: file, in: connection.monitor.serverCatalog) else { return false }
      connection.monitor.loraOverrides.setWeights(min: low, base: base, max: high, for: lora)
      return true
    }
    plugins.setLoRASettings = { file, update in
      guard let lora = LoRAOverrides.target(file: file, in: connection.monitor.serverCatalog) else { return false }
      connection.monitor.loraOverrides.apply(update, for: lora)
      return true
    }
    plugins.loraCatalog = { connection.monitor.catalog.loras }
    // The seamless tiling needs the custom server DT Hub brings: the managed one running the bundled program.
    plugins.customServer = { connection.managed.mode == .managed && connection.managed.usesBundledServer() }
    plugins.currentPrompts = { (generation.prompt, generation.negativePrompt) }
    plugins.promptGuide = {
      // A text for servers only (Ideogram's) is too long and made for another reader: plug-ins get no guide, as before.
      PromptLibrary.live.family(generation.family()).flatMap { $0.serverOnly ? nil : $0 }.map {
        PluginPromptGuide(
          label: $0.label, usesNegative: $0.negative, notes: $0.notes, familyPrompt: $0.body, words: $0.words,
          maxWords: $0.maxWords)
      }
    }
    plugins.startImageStrength = {
      guard control.inputs.image != nil else { return nil }
      return control.inputs.effectiveStrength(
        editModel: generation.isEditModel(),
        hasMargins: control.hasMargins(
          canvasWidth: generation.parameters.width, canvasHeight: generation.parameters.height))
    }
    plugins.startImagePath = { control.startImageURL?.path }
    plugins.startImageWindow = {
      control.startImageWindow(canvasWidth: generation.parameters.width, canvasHeight: generation.parameters.height)
    }
    let framed = FramedStartImage(
      folder: FileManager.default.temporaryDirectory.appendingPathComponent("DTHub-plugins", isDirectory: true))
    framed.onChange = { [weak plugins] in plugins?.refreshContext() }
    plugins.startImageFramedPath = {
      framed.path(
        for: control, canvasWidth: generation.parameters.width, canvasHeight: generation.parameters.height,
        fill: generation.marginFill, resampling: generation.resampling)
    }
    plugins.lastResultPath = { generation.session.results.first?.fileURL?.path }
    plugins.moodboardPaths = { control.moodboardURLs.map(\.path) }
    plugins.languageModels = {
      languageModel.availableModelsWithoutWaiting().map {
        let fields = languageModel.settings.assignments[$0.name]?.pluginFields
        return PluginLanguageModel(
          name: $0.name, path: $0.path, supportsImages: $0.supportsImages, family: fields?.family, use: fields?.use)
      }
    }
    // A model added to the folder meanwhile: the plug-ins hear about it as soon as the background scan sees it.
    languageModel.onFolderModelsChanged = { [weak plugins] in plugins?.refreshContext() }
    // The project: Control, the strip of results, the parameters and the plug-ins follow the one that is open.
    let projects = ProjectManager(
      outputFolder: { OutputSettingsStore().folder() }, selection: selection, legacy: .live,
      canSwitch: { !generation.isBusyForProjectSwitch() },
      onOpen: { project, reason in
        control.switchTo(storage: FileReferenceStorage(folder: project.controlFolder), fileURL: project.controlFile)
        queueStore.switchTo(folder: project.stateFolder.appendingPathComponent("Queue", isDirectory: true))
        await generation.session.switchHistory(to: ResultsHistoryStore(fileURL: project.resultsFile))
        generation.projectFolder = project.folder
        generation.projectName = project.name
        switch reason {
        case .created(let adoptsLegacy):
          // The first project ever keeps the session of before, as it keeps Control; a later one starts from zero.
          if !adoptsLegacy { generation.apply(nil) }
        case .reopened:
          generation.apply(ProjectImages.latestJob(in: project))
        case .launch:
          // A session read back at launch (this project's) is more recent than the last image: it stays.
          if !generation.sessionWasRestored { generation.apply(ProjectImages.latestJob(in: project)) }
        }
        // A local edit open in this project keeps the crop's size over the parameters just applied.
        generation.applyLocalEditSize()
        generation.saveSessionNow()
        plugins.projectChanged(project, adoptLegacy: reason == .created(adoptsLegacy: true))
      })
    plugins.currentProject = { projects.current.map { ($0, adoptLegacy: false) } }
    _projects = State(initialValue: projects)
    _remote = State(
      initialValue: RemoteControlModel(
        generation: generation, connection: connection, queueStore: queueStore, queueRunner: queueRunner,
        languageModel: languageModel, plugins: plugins, projects: projects))
    plugins.start(skipping: NSEvent.modifierFlags.contains(.option))
    _plugins = State(initialValue: plugins)
    // A download cut short by quitting leaves a hidden folder with part of a model: remove it.
    let leftovers = URL(fileURLWithPath: languageModel.settings.folder, isDirectory: true)
      .appendingPathComponent(RecommendedLanguageModel.folderName, isDirectory: true).deletingLastPathComponent()
    Task.detached { HubLanguageModelDownloader.removeLeftoverStaging(in: leftovers) }
  }

  var body: some Scene {
    WindowGroup(String(localized: "app.title")) {
      MainWindowView(
        workspace: workspace, connection: connection, generation: generation, plugins: plugins, projects: projects,
        queueStore: queueStore, queueRunner: queueRunner, snippets: snippets, updates: updates)
        .environment(canvasWindow)
        .environment(remote)
        .modifier(RemoteConsentModifier(coordinator: remote.consent))
        // The first-launch setup: only once a project is open, so it never competes with the project sheet.
        .sheet(
          isPresented: Binding(
            get: { onboarding.isPresented && projects.didStart && projects.current != nil },
            set: { if !$0 { onboarding.finish() } })
        ) {
          OnboardingSheet(
            state: onboarding, connection: connection, generation: generation, languageModel: languageModel,
            download: download, projects: projects)
        }
        .task {
          while !projects.didStart { try? await Task.sleep(for: .milliseconds(100)) }
          onboarding.presentIfFirstLaunch()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
          generation.saveSessionNow()
        }
        // LM Studio's models are read when the app opens and whenever it comes back to the front (LM Studio may have
        // been started meanwhile): the prompt buttons look for their model without waiting.
        .task { await languageModel.refreshServerModels() }
        // The update check: at most every 12 hours, in silence when GitHub cannot be reached.
        .task { await updates.checkOnLaunch() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
          Task { await languageModel.refreshServerModels() }
        }
    }
    .windowResizability(.contentMinSize)
    // The first launch (nothing saved yet) opens at a normal size, not as big as the screen.
    .defaultSize(width: 1100, height: 820)
    .commands {
      CommandGroup(replacing: .appInfo) {
        Button(String(localized: "about.menu")) { AboutPanel.show() }
      }
      CommandGroup(replacing: .help) {
        Button(String(localized: "onboarding.menu")) { onboarding.reopen() }
      }
      CommandMenu(String(localized: "tab.generation")) {
        GenerationCommands(generation: generation)
      }
      CommandMenu(String(localized: "menu.tabs")) {
        TabCommands(workspace: workspace)
      }
    }

    Window(String(localized: "results.title"), id: ResultsWindow.id) {
      ResultsView(controller: generation)
    }
    .windowResizability(.contentMinSize)

    Window(String(localized: "lora.manager.title"), id: LoRAManagerWindow.id) {
      LoRAManagerView(connection: connection, controller: generation)
    }
    .windowResizability(.contentMinSize)

    Window(String(localized: "canvas.window.title"), id: CanvasWindow.id) {
      CanvasWindowView(generation: generation, connection: connection)
        .environment(canvasWindow)
    }
    .windowResizability(.contentMinSize)

    // A tab in a window of its own: one window per tab, never put back at the next launch.
    WindowGroup(id: TabWindow.id, for: String.self) { $tabID in
      if let tabID {
        TabWindowView(
          tabID: tabID, workspace: workspace, generation: generation, connection: connection, plugins: plugins)
          .environment(canvasWindow)
          .environment(remote)
      }
    }
    .windowResizability(.contentMinSize)
    .defaultSize(TabWindow.defaultSize)
    .restorationBehavior(.disabled)
    .commandsRemoved()

    Settings {
      PreferencesView(
        connection: connection, generation: generation, languageModel: languageModel, download: download,
        plugins: plugins, projects: projects, updates: updates)
        .environment(remote)
    }
    .windowResizability(.contentSize)
  }
}
