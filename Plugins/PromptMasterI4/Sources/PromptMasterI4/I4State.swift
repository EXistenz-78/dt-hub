import DTHubPluginKit
import Foundation
import SwiftUI

/// What the tab shows and edits.
@MainActor
final class I4State: ObservableObject {
  let data: I4Data
  let catalog: I4Catalog
  private var store: I4Store
  /// Where the session was kept before projects: what the first project adopts.
  private let legacyStorage: any SessionStorage
  private let shuffler: (I4Catalog, StyleMode) -> Set<String>
  private let colorMaker: () -> String
  let italian: Bool

  @Published var document: I4Document { didSet { persist() } }
  /// The JSON edited by hand: while it is set, it is what «Send» sends.
  @Published private(set) var editedJSON: String? { didSet { persist() } }
  @Published var openSections: Set<String> { didSet { persist() } }
  @Published var openCategories: Set<String> { didSet { persist() } }
  @Published var expandedElements: Set<Int> { didSet { persist() } }
  @Published var status = ""
  @Published var isSending = false
  /// «Write with LLM» is running.
  @Published var isWriting = false
  /// The JSON edited by hand when the writing began: an edit made after that is the user's and is kept.
  private var editedAtStart: String?
  @Published var active = false
  /// The element selected on the canvas or in the list (view state: not remembered).
  @Published var selectedElement: Int?
  /// Where the master prompt and the user's own file are read from (every time it writes).
  private let promptFolder: DTHubPromptFolder
  /// The size of the Generation tab, as the app last said it: the canvas takes its proportions.
  @Published private(set) var generationSize: CGSize?

  init(
    data: I4Data = I4Data.load(), promptFolder: DTHubPromptFolder = I4Prompts.folder(), store: I4Store = I4Store(), italian: Bool = L.systemIsItalian,
    shuffler: @escaping (I4Catalog, StyleMode) -> Set<String> = { catalog, mode in
      var generator = SystemRandomNumberGenerator()
      return I4Shuffler.pick(catalog: catalog, mode: mode, using: &generator)
    },
    colorMaker: @escaping () -> String = {
      var generator = SystemRandomNumberGenerator()
      return Palette.random(using: &generator)
    }
  ) {
    self.data = data
    self.promptFolder = promptFolder
    self.store = store
    legacyStorage = store.storage
    self.italian = italian
    self.shuffler = shuffler
    self.colorMaker = colorMaker
    let catalog = I4Catalog(database: data.database, config: data.config)
    self.catalog = catalog
    let session = store.load()
    var document = session.document
    // A choice that is no longer in the vocabulary or not shown in the mode would only confuse the lists.
    document.setMode(document.mode, catalog: catalog)
    self.document = document
    editedJSON = session.editedJSON
    openSections = Set(session.openSections)
    openCategories = Set(session.openCategories)
    expandedElements = Set(session.expandedElements)
    let notes =
      data.warnings.map { Self.text(for: $0, italian: italian) }
      + catalog.missingCategories.map { L.format(.missingCategory, $0, italian: italian) }
      + I4Prompts.problems(in: promptFolder)
    status = notes.joined(separator: " ")
  }

  private static func text(for warning: DataWarning, italian: Bool) -> String {
    switch warning {
    case .unreadable(let file): return L.format(.unreadableFile, file, italian: italian)
    case .unknownSchema(let file): return L.format(.unknownSchema, file, italian: italian)
    case .repeatedIDs(let file): return L.format(.repeatedIDs, file, italian: italian)
    }
  }

  // MARK: What the app says

  func update(generationSize: CGSize?) { self.generationSize = generationSize }

  /// The language models and the family of the image model, as the app last said them (for choosing who writes).
  private(set) var languageModels: [DTHubLanguageModel] = []
  private(set) var contextFamily: String?

  func update(models: [DTHubLanguageModel], family: String?) {
    languageModels = models
    contextFamily = family
  }

  /// The model assigned to the family in Settings › LLM (nil: the app chooses the one on "all others").
  var writeModel: String? { LLMChoice.model(family: contextFamily, languageModels: languageModels) }

  /// Width over height of the Generation tab; a square until the app has said.
  var canvasAspect: Double {
    guard let size = generationSize, size.width > 0, size.height > 0 else { return 1 }
    return Double(size.width / size.height)
  }

  // MARK: The lists

  func isChosen(_ termID: String) -> Bool { document.selection.contains(termID) }
  func choose(_ termID: String) { document.choose(termID, catalog: catalog) }
  func setMode(_ mode: StyleMode) { document.setMode(mode, catalog: catalog) }
  func shuffle() { document.selection = shuffler(catalog, document.mode) }

  func isOpen(section id: String) -> Bool { openSections.contains(id) }
  func isOpen(category id: String) -> Bool { openCategories.contains(id) }
  func toggleOpen(section id: String) { if !openSections.insert(id).inserted { openSections.remove(id) } }
  func toggleOpen(category id: String) { if !openCategories.insert(id).inserted { openCategories.remove(id) } }

  // MARK: The palette

  func addColor() { document.addColor(colorMaker()) }
  func addColor(toElement id: Int) { document.addElementColor(id, colorMaker()) }

  // MARK: The elements

  func addElement(_ type: ElementType) {
    let id = document.addElement(type: type)
    expandedElements.insert(id)
  }

  /// The binding of a field of an element. It reads the document, not the copy of the element the card was drawn with: a stale
  /// copy hands the editor the old text between two keystrokes and the cursor jumps to the end. `fallback` only counts when
  /// the element is gone in the meantime.
  func elementBinding<T>(_ id: Int, _ keyPath: WritableKeyPath<I4Element, T>, fallback: T) -> Binding<T> {
    Binding(
      get: { [unowned self] in document.elements.first { $0.id == id }?[keyPath: keyPath] ?? fallback },
      set: { [unowned self] value in document.updateElement(id) { $0[keyPath: keyPath] = value } })
  }

  func removeElement(_ id: Int) {
    document.removeElement(id)
    expandedElements.remove(id)
    if selectedElement == id { selectedElement = nil }
  }

  var hasGeneralContent: Bool { document.hasGeneralContent }
  var hasElements: Bool { !document.elements.isEmpty }
  var canClearGeneral: Bool { hasGeneralContent && !isWriting }
  var canClearElements: Bool { hasElements && !isWriting }

  /// Empties the General card. The JSON edited by hand is not touched (its Restore button is where it goes).
  func clearGeneral() {
    document.clearGeneral()
    document.pruneWritten(catalog: catalog)
  }

  /// Takes every element away, with their selection and their open cards.
  func clearElements() {
    document.clearElements()
    expandedElements = []
    selectedElement = nil
    document.pruneWritten(catalog: catalog)
  }

  func toggleExpanded(_ id: Int) { if !expandedElements.insert(id).inserted { expandedElements.remove(id) } }

  // MARK: The canvas

  /// The elements that have a box, in the order of the list (the stacking order), with their numbers.
  var canvasItems: [CanvasItem] {
    document.elements.enumerated().compactMap { index, element in
      element.bbox.map { CanvasItem(id: element.id, number: index + 1, type: element.type, box: $0) }
    }
  }

  func select(_ id: Int?) { selectedElement = id }

  /// The number of the selected element when it has no position: the next box drawn is its own.
  var elementToPlace: Int? {
    document.elements.firstIndex { $0.id == selectedElement && $0.bbox == nil }.map { $0 + 1 }
  }

  /// A gesture on the canvas is over (spec §5). A box drawn goes to the selected element if it has no position, and
  /// otherwise makes a new object; a click on empty canvas selects
  /// nothing; moving or resizing sets the box and selects it; a click on a tag selects the box, and
  /// when it is already selected changes its type.
  func canvasEnd(_ drag: CanvasDrag, geometry: CanvasGeometry) {
    switch drag.mode {
    case .draw:
      guard let box = geometry.result(of: drag) else {
        selectedElement = nil
        return
      }
      let id: Int
      if let index = elementToPlace {
        id = document.elements[index - 1].id
        document.updateElement(id) { $0.bbox = box }
      } else {
        id = document.addElement(type: .obj, bbox: box)
      }
      expandedElements.insert(id)
      selectedElement = id
    case .move(let id, _), .resize(let id, _, _):
      if drag.moved, let box = geometry.result(of: drag) { document.updateElement(id) { $0.bbox = box } }
      selectedElement = id
    case .tag(let id):
      guard !drag.moved else { return }
      if selectedElement == id { document.toggleType(id) } else { selectedElement = id }
    }
  }

  // MARK: The JSON

  /// The caption made from the fields.
  var generatedJSON: String { document.caption(catalog: catalog).json }
  var hasEditedJSON: Bool { editedJSON != nil }
  /// What «Send» sends and the review window shows.
  var jsonText: String { editedJSON ?? generatedJSON }

  /// The review window changed the text: a text equal to the caption of the fields is no edit at all.
  func editJSON(_ text: String) { editedJSON = text == generatedJSON ? nil : text }
  func restoreJSON() { editedJSON = nil }

  /// The plug-in is on, nothing is being sent and there is something to send (a text emptied by hand sends nothing).
  var canSend: Bool { active && !isSending && !isWriting && !jsonText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

  // MARK: The import

  /// The caption read from the Generation prompt; nil when the prompt is not one.
  @Published private(set) var importable: I4Import.Caption?

  func update(generationPrompt prompt: String) { importable = I4Import.parse(prompt) }

  var canImport: Bool { active && !isWriting && !isSending && importable != nil }
  /// Something an import would replace.
  var hasContent: Bool { hasGeneralContent || hasElements || hasEditedJSON }

  /// The button: false when the prompt is not a caption or the tab is busy.
  @discardableResult
  func importFromGeneration() -> Bool {
    guard canImport, let importable else { return false }
    apply(imported: importable)
    return true
  }

  func apply(imported: I4Import.Caption) {
    document = document.importing(imported, catalog: catalog)
    editedJSON = nil
    expandedElements = []
    selectedElement = nil
    status = L.format(.imported, document.elements.count, italian: italian)
  }

  // MARK: The language model

  /// Every field with its state, for the table and the request.
  var fields: [I4FieldInfo] { document.fields(catalog: catalog) }
  var fieldsToWrite: [I4FieldInfo] { fields.filter(\.needsWriting) }
  var canWrite: Bool { active && !isWriting && !isSending && !fieldsToWrite.isEmpty }

  var writeSystem: String { I4Prompts.system(in: promptFolder) }
  var writeOptions: DTHubLLMOptions {
    let settings = data.config.options
    return DTHubLLMOptions(
      temperature: settings.temperature, maxTokens: settings.maxTokens, thinking: settings.thinking, timeout: settings.timeout)
  }

  /// The writing begins: the buttons are off and the hand-edited JSON, if any, is noted.
  func beginWriting() {
    isWriting = true
    editedAtStart = editedJSON
  }

  /// Keeps the sentences that came back, throws away those of fields that are gone, and, when there is something new, the
  /// JSON edited by hand (which would hide it). Nothing is thrown away when nothing was written.
  func apply(_ outcome: I4Writer.Outcome) {
    guard !outcome.phrases.isEmpty else {
      status = outcome.status
      return
    }
    document.written.merge(outcome.phrases) { _, new in new }
    document.pruneWritten(catalog: catalog)
    var lines = [outcome.status]
    if editedJSON != nil {
      if editedJSON == editedAtStart {
        editedJSON = nil
        lines.append(L.text(.handEditedDropped, italian: italian))
      } else {
        lines.append(L.text(.handEditedKept, italian: italian))
      }
    }
    status = lines.filter { !$0.isEmpty }.joined(separator: " ")
  }

  /// True while a project's session is being read into the tab: the changes that causes are not written back.
  private var isRestoring = false

  /// The app opened a project: the tab shows that project's session (`adoptLegacy`: the first project ever takes the
  /// session the tab had before). The folder is the plug-in's own folder in the project.
  func switchProject(folder: URL, adoptLegacy: Bool) {
    store.storage = FileStorage(folder: folder)
    if adoptLegacy { store.adoptLegacy(from: legacyStorage) }
    let session = store.load()
    var document = session.document
    document.setMode(document.mode, catalog: catalog)
    isRestoring = true
    self.document = document
    editedJSON = session.editedJSON
    openSections = Set(session.openSections)
    openCategories = Set(session.openCategories)
    expandedElements = Set(session.expandedElements)
    selectedElement = nil
    isRestoring = false
  }

  private func persist() {
    guard !isRestoring else { return }
    store.save(
      I4Session(
        document: document, editedJSON: editedJSON, openSections: openSections.sorted(),
        openCategories: openCategories.sorted(), expandedElements: expandedElements.sorted()))
  }
}
