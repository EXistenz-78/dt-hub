import AppKit
import HubCore
import HubKit
import LLMBridge
import SwiftUI
import UniformTypeIdentifiers

/// Preferences › LLM (spec §9): the models folder, the family and use of each installed model, downloading the
/// recommended one (only when asked), the memory behavior, and a test question with or
/// without an image.
struct LanguagePreferencesView: View {
  @Bindable var manager: LanguageModelManager
  let download: LanguageModelDownloadController
  let connection: DrawThingsConnection

  @State private var models: [LanguageModelDescriptor] = []
  @State private var folderAccess: FolderAccess = .readable
  @State private var confirmingDownload = false
  /// A sample question, so the test can be tried at once.
  @State private var question = String(localized: "prefs.llm.test.sample")
  @State private var imageURL: URL?
  @State private var answer = ""
  @State private var asking = false
  @State private var askError: LanguageModelError?
  /// The address as typed (saved on Return, when it is this Mac's).
  @State private var serverAddress = ""
  @State private var addressInvalid = false
  /// "Connected, N models" after the Test button.
  @State private var serverStatus: String?

  private var folderURL: URL { URL(fileURLWithPath: manager.settings.folder, isDirectory: true) }
  private var hasRecommended: Bool {
    models.contains { $0.name == RecommendedLanguageModel.folderName }
  }

  var body: some View {
    Form {
      backendSection
      if manager.settings.backend == .folder {
        folderSection
      } else {
        serverSection
      }
      PromptLibrarySection()
      memorySection
      testSection
    }
    .formStyle(.grouped)
    .onAppear {
      serverAddress = manager.settings.serverURL
      reload()
    }
    .onChange(of: manager.settings.backend) { reload() }
    .onChange(of: download.completed) {
      manager.reconcileAssignments(downloaded: RecommendedLanguageModel.folderName)
      models = manager.availableModels()
    }
    .confirmationDialog(
      String(localized: "prefs.llm.download.confirm.title"), isPresented: $confirmingDownload, titleVisibility: .visible
    ) {
      Button("prefs.llm.download.confirm.button", action: startDownload)
    } message: {
      Text(
        String(
          format: String(localized: "prefs.llm.download.confirm.message"), RecommendedLanguageModel.repository,
          ByteCountFormatter.string(fromByteCount: RecommendedLanguageModel.approximateBytes, countStyle: .file),
          manager.settings.folder))
    }
  }

  // MARK: Source

  /// Folder of MLX models (the original way) or LM Studio's server: one at a time, like the Draw Things server.
  private var backendSection: some View {
    Section {
      Picker("prefs.llm.backend", selection: $manager.settings.backend) {
        Text("prefs.llm.backend.folder").tag(LanguageModelBackend.folder)
        Text("prefs.llm.backend.lmStudio").tag(LanguageModelBackend.lmStudio)
      }
      .pickerStyle(.segmented)
    }
  }

  // MARK: LM Studio server

  private var serverSection: some View {
    Section {
      HStack(spacing: DS.controlGap) {
        TextField("prefs.llm.server.address", text: $serverAddress)
          .onSubmit(applyAddress)
        Button("prefs.llm.server.test", action: testServer)
      }
      serverAppRow
      if addressInvalid {
        Text("prefs.llm.server.invalid")
          .foregroundStyle(DS.remove)
      }
      if let serverStatus {
        Text(verbatim: serverStatus)
          .font(.caption)
          .foregroundStyle(manager.serverError == nil ? Color.secondary : DS.remove)
      } else if let error = manager.serverError {
        Text(verbatim: LanguageModelErrorText.message(error))
          .font(.caption)
          .foregroundStyle(DS.remove)
      }
      if models.isEmpty, manager.serverError == nil {
        Text("prefs.llm.server.noModels")
          .foregroundStyle(.secondary)
      }
      ForEach(models) { model in
        modelRow(model)
        if !model.supportsImages || manager.settings.serverVisionModels.contains(model.name) {
          Toggle("prefs.llm.server.vision", isOn: visionBinding(model.name))
            .font(.caption)
        }
      }
      Stepper(
        value: $manager.settings.serverThinkingTokens, in: LanguageModelSettings.thinkingTokensRange, step: 1024
      ) {
        Text(
          manager.settings.serverThinkingTokens == 0
            ? String(localized: "prefs.llm.server.thinking.none")
            : String(format: String(localized: "prefs.llm.server.thinking"), manager.settings.serverThinkingTokens))
      }
      .onChange(of: manager.settings.serverThinkingTokens) { reload() }
      if !models.isEmpty {
        Text("prefs.llm.assign.note")
          .font(.caption).foregroundStyle(.secondary)
      }
    } footer: {
      Text("prefs.llm.server.note")
        .foregroundStyle(.secondary)
    }
  }

  /// The app that runs the server, opened when the server does not answer.
  @ViewBuilder private var serverAppRow: some View {
    HStack(spacing: DS.controlGap) {
      Button("prefs.llm.server.app", action: chooseServerApp)
      if !manager.settings.serverAppPath.isEmpty {
        Text(verbatim: URL(fileURLWithPath: manager.settings.serverAppPath).deletingPathExtension().lastPathComponent)
          .help(manager.settings.serverAppPath)
        Button {
          manager.settings.serverAppPath = ""
        } label: {
          Image(systemName: "xmark.circle.fill")
        }
        .buttonStyle(.plain)
        .accessibilityLabel(String(localized: "prefs.llm.server.app.remove"))
      }
    }
    Text("prefs.llm.server.app.note")
      .font(.caption)
      .foregroundStyle(.secondary)
  }

  private func chooseServerApp() {
    let panel = NSOpenPanel()
    panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
    panel.allowedContentTypes = [.application]
    panel.canChooseDirectories = false
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url { manager.settings.serverAppPath = url.path }
  }

  /// "Reads images" for a server model the server does not say reads pictures; kept in the settings.
  private func visionBinding(_ name: String) -> Binding<Bool> {
    Binding(
      get: { manager.settings.serverVisionModels.contains(name) },
      set: { isOn in
        if isOn {
          manager.settings.serverVisionModels.insert(name)
        } else {
          manager.settings.serverVisionModels.remove(name)
        }
        reload()
      })
  }

  /// Saves the address when it is this Mac's and reads the models again; otherwise says why not.
  private func applyAddress() {
    guard let url = LMStudioAddress.validated(serverAddress) else {
      addressInvalid = true
      return
    }
    addressInvalid = false
    serverAddress = url.absoluteString
    manager.settings.serverURL = url.absoluteString
    reload()
  }

  private func testServer() {
    applyAddress()
    guard !addressInvalid else { return }
    Task {
      await manager.refreshServerModels()
      refresh()
      serverStatus =
        manager.serverError == nil
        ? String(format: String(localized: "prefs.llm.server.connected"), manager.serverModels.count) : nil
    }
  }

  /// Reads the folder, and the server's models when that is the source.
  private func reload() {
    refresh()
    Task {
      await manager.refreshServerModels()
      refresh()
    }
  }

  // MARK: Folder and model

  private var folderSection: some View {
    Section {
      HStack(spacing: DS.controlGap) {
        TextField("prefs.llm.folder", text: $manager.settings.folder)
          .onSubmit(refresh)
        Button("prefs.server.choose", action: chooseFolder)
        Button("prefs.output.reveal", action: revealFolder)
      }
      if models.isEmpty {
        switch folderAccess {
        case .missing:
          Text("prefs.llm.folder.missing")
            .foregroundStyle(.secondary)
        case .denied:
          Text("prefs.folder.denied")
            .foregroundStyle(DS.remove)
          PrivacySettingsLink()
        case .readable:
          Text(String(format: String(localized: "prefs.llm.noModels"), manager.settings.folder))
            .foregroundStyle(.secondary)
        }
      } else {
        ForEach(models) { model in
          modelRow(model)
        }
        Text("prefs.llm.assign.note")
          .font(.caption).foregroundStyle(.secondary)
      }
      downloadRow
    } footer: {
      Text("prefs.llm.folder.note")
        .foregroundStyle(.secondary)
    }
  }

  /// One installed LLM: its family and use. A family key not in the menu (a server not connected now) stays selectable.
  private func modelRow(_ model: LanguageModelDescriptor) -> some View {
    let binding = Binding<LanguageModelAssignment>(
      get: {
        manager.settings.assignments[model.name] ?? LanguageModelAssignment(family: .none, use: .both)
      },
      set: { manager.settings.assignments[model.name] = $0 })
    var families = LanguageModelFamilyOptions.list(
      catalogFamilies: connection.monitor.catalog.models.compactMap(\.family), library: .live)
    if case .family(let key) = binding.wrappedValue.family, !families.contains(where: { $0.key == key }) {
      families.append((key: key, label: key))
    }
    let shadowed = LanguageModelRouter.shadowed(models: models, assignments: manager.settings.assignments)
    return VStack(alignment: .leading, spacing: 4) {
      HStack(spacing: DS.controlGap) {
        Text(verbatim: label(of: model))
        if shadowed.contains(model.name) {
          Image(systemName: "exclamationmark.triangle")
            .foregroundStyle(DS.remove)
            .help(String(localized: "prefs.llm.shadowed"))
            .accessibilityLabel(String(localized: "prefs.llm.shadowed"))
        }
      }
      HStack(alignment: .top, spacing: 0) {
        VStack(alignment: .leading, spacing: 2) {
          Text("prefs.llm.family").textCase(.uppercase).font(.caption2).foregroundStyle(.secondary)
          Picker("prefs.llm.family", selection: binding.family) {
            Text("prefs.llm.family.none").tag(LanguageModelFamily.none)
            Divider()
            ForEach(families, id: \.key) { Text(verbatim: $0.label).tag(LanguageModelFamily.family($0.key)) }
            Divider()
            Text("prefs.llm.family.all").tag(LanguageModelFamily.allOthers)
          }
          .labelsHidden()
          .fixedSize()
        }
        Spacer(minLength: 32)
        VStack(alignment: .trailing, spacing: 2) {
          Text("prefs.llm.use").textCase(.uppercase).font(.caption2).foregroundStyle(.secondary)
          Picker("prefs.llm.use", selection: binding.use) {
            Text("prefs.llm.use.enhance").tag(LanguageModelUse.enhance)
            Text("prefs.llm.use.describe").tag(LanguageModelUse.describe)
            Text("prefs.llm.use.both").tag(LanguageModelUse.both)
            Text("prefs.llm.use.i2i").tag(LanguageModelUse.i2i)
            Text("prefs.llm.use.t2i").tag(LanguageModelUse.t2i)
            Text("prefs.llm.use.plugins").tag(LanguageModelUse.pluginsOnly)
          }
          .labelsHidden()
          .fixedSize()
          .disabled(binding.wrappedValue.family == .none)
        }
      }
    }
    .padding(.vertical, 2)
  }

  @ViewBuilder private var downloadRow: some View {
    if let progress = download.progress {
      HStack(spacing: DS.controlGap) {
        ProgressView(value: progress)
        Button("prefs.llm.download.cancel") { download.cancel() }
      }
    } else if !hasRecommended {
      Button {
        confirmingDownload = true
      } label: {
        Text(
          String(
            format: String(localized: "prefs.llm.download.button"),
            ByteCountFormatter.string(fromByteCount: RecommendedLanguageModel.approximateBytes, countStyle: .file)))
      }
    }
    if let failure = download.failure {
      if case .folderNotWritable = failure {
        Text(String(format: String(localized: "llm.download.noWritePermission"), manager.settings.folder))
          .foregroundStyle(DS.remove)
          .font(.caption)
        PrivacySettingsLink()
      } else {
        Text(String(format: String(localized: "prefs.llm.download.error"), LanguageModelErrorText.message(failure)))
          .foregroundStyle(DS.remove)
          .font(.caption)
      }
    }
  }

  private func label(of model: LanguageModelDescriptor) -> String {
    // A server model has no files here: no size to show.
    if model.path.hasPrefix(ServerModelList.idPrefix) {
      return model.supportsImages
        ? String(format: String(localized: "prefs.llm.model.vision.server"), model.name) : model.name
    }
    let size = ByteCountFormatter.string(fromByteCount: model.sizeBytes, countStyle: .file)
    return model.supportsImages
      ? String(format: String(localized: "prefs.llm.model.vision"), model.name, size) : "\(model.name) · \(size)"
  }

  private func refresh() {
    manager.reconcileAssignments()
    models = manager.availableModels()
    folderAccess = FolderAccess.access(of: manager.settings.folder)
  }

  /// Creates the models folder if needed and shows it in the Finder.
  private func revealFolder() {
    try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
    NSWorkspace.shared.open(folderURL)
    refresh()
  }

  private func chooseFolder() {
    let panel = NSOpenPanel()
    panel.canChooseFiles = false
    panel.canChooseDirectories = true
    panel.canCreateDirectories = true
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK, let url = panel.url {
      manager.settings.folder = url.path
      refresh()
    }
  }

  /// Downloads the recommended model into `<folder>/mlx-community/…` (only after the user
  /// confirmed the dialog that names it, its size and where it goes). The download belongs to
  /// the app: it goes on if this window is closed.
  private func startDownload() {
    download.start(
      repository: RecommendedLanguageModel.repository,
      to: folderURL.appendingPathComponent(RecommendedLanguageModel.folderName, isDirectory: true))
  }

  // MARK: Memory

  private var memorySection: some View {
    Section {
      // With LM Studio's server the memory is the server's: only freeing the image model still applies.
      if manager.settings.backend == .folder {
        Toggle("prefs.llm.freeAtRun", isOn: $manager.settings.freeAtRun)
      }
      Toggle("prefs.llm.freeImageModel", isOn: $manager.settings.freeImageModelForLanguageModel)
        .disabled(connection.managed.mode != .managed)
      if manager.settings.backend == .folder {
        Stepper(
          value: $manager.settings.idleMinutes, in: LanguageModelSettings.idleRange, step: 5
        ) {
          Text(
            manager.settings.idleMinutes == 0
              ? String(localized: "prefs.llm.idle.never")
              : String(format: String(localized: "prefs.llm.idle"), manager.settings.idleMinutes))
        }
      }
    } header: {
      Text("prefs.llm.memory")
    } footer: {
      VStack(alignment: .leading, spacing: 4) {
        if connection.managed.mode != .managed {
          Text("prefs.llm.freeImageModel.unavailable")
        } else if manager.settings.freeImageModelForLanguageModel {
          Text("prefs.llm.freeImageModel.cost")
        }
      }
      .foregroundStyle(.secondary)
    }
  }

  // MARK: Test

  private var testSection: some View {
    Section {
      TextField("prefs.llm.test.question", text: $question, axis: .vertical)
        .lineLimit(1...4)
      HStack(spacing: DS.controlGap) {
        Button("prefs.llm.test.image", action: chooseImage)
        if let imageURL {
          Text(verbatim: imageURL.lastPathComponent)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
          Button {
            self.imageURL = nil
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.plain)
          .accessibilityLabel(String(localized: "prefs.llm.test.removeImage"))
        }
        Spacer(minLength: DS.controlGap)
        Button(action: ask) {
          Label {
            Text("prefs.llm.test.ask")
          } icon: {
            DSLLMSymbol()
          }
        }
          .buttonStyle(DSPillButtonStyle(prominent: true))
          .disabled(asking || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
      }
      HStack(spacing: DS.controlGap) {
        if asking { ProgressView().controlSize(.small) }
        Text(verbatim: stateLine)
          .font(.caption)
          .foregroundStyle(askError == nil ? Color.secondary : DS.remove)
      }
      if !answer.isEmpty {
        Text(verbatim: answer)
          .textSelection(.enabled)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    } header: {
      Text("prefs.llm.test")
    }
  }

  private var stateLine: String {
    if let askError { return LanguageModelErrorText.message(askError) }
    switch manager.state {
    case .unloaded: return String(localized: "prefs.llm.state.unloaded")
    case .loading(let name): return String(format: String(localized: "prefs.llm.state.loading"), name)
    case .ready(let name): return String(format: String(localized: "prefs.llm.state.ready"), name)
    case .failed(let error): return LanguageModelErrorText.message(error)
    }
  }

  private func chooseImage() {
    let panel = NSOpenPanel()
    panel.allowedContentTypes = [.image]
    panel.allowsMultipleSelection = false
    if panel.runModal() == .OK { imageURL = panel.url }
  }

  private func ask() {
    asking = true
    askError = nil
    answer = ""
    Task {
      do {
        answer = try await manager.respond(to: question, images: imageURL.map { [$0] } ?? [])
      } catch {
        askError = error as? LanguageModelError ?? .generationFailed(error.localizedDescription)
      }
      asking = false
    }
  }
}

/// The words for what went wrong with the language model.
/// The line under the Enhance/Generate Prompt buttons when an operation did not produce a prompt.
enum PromptAssistantText {
  static func message(_ failure: PromptAssistant.Failure) -> String {
    switch failure {
    case .model(let error): return LanguageModelErrorText.message(error)
    case .emptyPrompt: return String(localized: "prompt.assist.error.empty")
    case .noImage: return String(localized: "prompt.assist.error.noImage")
    case .emptyAnswer: return String(localized: "prompt.assist.error.noAnswer")
    }
  }
}

enum LanguageModelErrorText {
  static func message(_ error: any Error) -> String {
    guard let error = error as? LanguageModelError else { return error.localizedDescription }
    switch error {
    case .noModelSelected: return String(localized: "llm.error.noModel")
    case .imagesNotSupported: return String(localized: "llm.error.noImages")
    case .interrupted: return String(localized: "llm.error.interrupted")
    case .modelNotFound(let name): return String(format: String(localized: "llm.error.modelNotFound"), name)
    case .notEnoughMemory(let needed, let available):
      return String(
        format: String(localized: "llm.error.memory"), ByteCountFormatter.string(fromByteCount: needed, countStyle: .memory),
        ByteCountFormatter.string(fromByteCount: available, countStyle: .memory))
    case .loadFailed(let detail): return String(format: String(localized: "llm.error.load"), detail)
    case .generationFailed(let detail): return String(format: String(localized: "llm.error.generation"), detail)
    case .downloadFailed(let detail): return detail
    case .folderNotWritable(let path): return String(format: String(localized: "llm.download.noWritePermission"), path)
    }
  }
}
