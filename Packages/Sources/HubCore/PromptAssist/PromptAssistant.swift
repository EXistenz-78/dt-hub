import Foundation
import HubKit
import Observation

/// Enhance Prompt and Generate Prompt: asks the language model and returns the new prompt (and negative prompt).
/// The caller writes the result into its fields; the assistant knows nothing about them. One operation at a time.
@MainActor
@Observable
public final class PromptAssistant {
  public enum Kind: Equatable, Sendable { case enhance, describe }
  public enum Failure: Equatable, Sendable {
    case emptyPrompt, noImage, emptyAnswer
    case model(LanguageModelError)
  }

  /// The LLM chosen for an operation and what its folder says about it.
  public struct Choice: Sendable {
    public let model: LanguageModelDescriptor
    public let profile: LanguageModelProfile

    public init(model: LanguageModelDescriptor, profile: LanguageModelProfile) {
      self.model = model
      self.profile = profile
    }
  }

  /// Something worth saying about an operation that did work.
  public enum Note: Equatable, Sendable {
    /// Enhance went with the text only: no LLM for it reads images.
    case imagesNotSent
    /// Ideogram's magic prompt wrote from the text alone: the pictures of the Control tab were not sent.
    case magicPromptTextOnly
  }

  /// Picks the LLM for a task on a family (nil = unknown); `LanguageModelNeeds` says whether the Control tab has
  /// pictures (which uses apply) and whether the request carries them (the LLM must read them).
  public typealias Resolve = @MainActor (LanguageModelTask, String?, LanguageModelNeeds) -> Result<Choice, LanguageModelError>
  public typealias Respond = @MainActor (String, [URL], LanguageModelOptions, LanguageModelDescriptor) async throws(
    LanguageModelError
  ) -> String
  /// The two questions with a LoRA attached (`LanguageModelManager`); nil when the first answer was of no use.
  public typealias RespondWithAdapter = @MainActor (
    URL, AdapterRequest, @escaping @Sendable (String) -> AdapterRequest?, LanguageModelDescriptor
  ) async throws(LanguageModelError) -> String?

  @ObservationIgnored private let respondWithAdapter: RespondWithAdapter?
  @ObservationIgnored private let resolve: Resolve
  /// Run before the LLM is chosen, with `working` already set: the source may have to be started first.
  @ObservationIgnored private let prepare: @MainActor () async -> Void
  @ObservationIgnored private let respond: Respond
  @ObservationIgnored private let library: PromptLibrary
  /// The display ratio of a picture, for a model that is told it.
  @ObservationIgnored private let imageRatio: (URL) -> String?
  /// What the fields held before the last successful operation, and what that operation wrote.
  private var undo: (before: PromptPair, written: PromptPair)?

  /// Nil = idle; the buttons are disabled while it is not.
  public private(set) var working: Kind?
  /// Of the last operation; every new operation clears it.
  public private(set) var failure: Failure?
  /// Of the last operation; every new operation clears it.
  public private(set) var note: Note?

  public init(
    resolve: @escaping Resolve, respond: @escaping Respond, library: PromptLibrary = .builtIn,
    imageRatio: @escaping (URL) -> String? = PromptBrief.aspectRatio, respondWithAdapter: RespondWithAdapter? = nil,
    prepare: @escaping @MainActor () async -> Void = {}
  ) {
    self.prepare = prepare
    self.respondWithAdapter = respondWithAdapter
    self.resolve = resolve
    self.respond = respond
    self.library = library
    self.imageRatio = imageRatio
  }

  /// With `images` (the start image and the Moodboard pictures that are on) they go to the LLM, numbered; when no LLM
  /// for Enhance reads images the text goes alone and `note` says so. An Ideogram 4 model with an LLM that carries Ideogram's
  /// LoRA gets the JSON caption instead, written for the shape of `canvas` (the size to generate); not when the model
  /// `editsImages` and there are pictures, where the text is an instruction about them.
  public func enhance(
    _ current: PromptPair, family: String?, images: EnhanceImages = EnhanceImages(), canvas: (width: Int, height: Int)? = nil,
    editsImages: Bool = false, instructions: String = ""
  ) async -> PromptPair? {
    guard working == nil else { return nil }
    guard !current.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      failure = .emptyPrompt
      return nil
    }
    let ratio = canvas.flatMap { PromptBrief.reducedRatio(width: $0.width, height: $0.height) } ?? "1:1"
    // The extra instructions go in the request itself where the request is free text; to a model that takes the user's text as
    // it is (its own system prompt, the PUP, the expander, the LoRA) they follow the text. Undo restores `current`.
    let asked = PromptPair(prompt: PromptBrief.withInstructions(current.prompt, instructions), negative: current.negative)
    return await run(
      .enhance, current: current, asked: asked, family: family, withImages: !images.isEmpty, ratio: ratio,
      instructsAboutImages: editsImages && !images.isEmpty
    ) {
      choice, withImages in
      let attached = withImages ? images : EnhanceImages()
      if let expander = choice.profile.expander {
        return PromptBrief.enhance(asked, expander: expander, images: attached, ratio: imageRatio)
      }
      if let pup = choice.profile.pup { return PromptBrief.enhance(asked, pup: pup, images: attached) }
      if let own = choice.profile.systemPrompt(for: .enhance, withImages: withImages) {
        return PromptBrief.enhance(asked, ownSystem: own, generation: choice.profile.generation, images: attached, library: library)
      }
      if Self.isServerIdeogram(family, choice.model) {
        // Through a server there is no LoRA: the Family prompt asks for the caption (a text idea) or the instruction caption
        // (an edit, which needs the pictures: without them the plain Enhance is better than a caption of the instruction).
        if editsImages, attached.isEmpty, !images.isEmpty {
          return PromptBrief.enhance(current, family: nil, images: attached, instructions: instructions, library: library)
        }
        let editing = editsImages ? attached : EnhanceImages()
        if !attached.isEmpty, editing.isEmpty { note = .magicPromptTextOnly }
        return PromptBrief.enhanceIdeogram(
          current, family: family, images: editing, ratio: ratio, imageRatio: imageRatio, instructions: instructions,
          library: library)
      }
      return PromptBrief.enhance(
        current, family: promptFamily(family, for: choice.model), images: attached, instructions: instructions, library: library)
    }
  }

  /// Generate Prompt. With a `focus` (a picture dropped on «Soggetto» / «Stile») the text of the prompt field goes too, and
  /// one sentence says what to take from the picture and what from the text.
  public func describe(
    imageAt url: URL?, current: PromptPair, family: String?, focus: DescribeFocus? = nil
  ) async -> PromptPair? {
    guard working == nil else { return nil }
    guard let url else {
      failure = .noImage
      return nil
    }
    return await run(.describe, current: current, family: family, withImages: true) { choice, _ in
      if let expander = choice.profile.expander {
        return PromptBrief.describe(imageAt: url, current: current, expander: expander, focus: focus)
      }
      if let pup = choice.profile.pup {
        return PromptBrief.describe(imageAt: url, current: current, pup: pup, focus: focus)
      }
      if let own = choice.profile.systemPrompt(for: .describe) {
        if let focus {
          return PromptBrief.describe(
            imageAt: url, ownSystem: own, generation: choice.profile.generation, current: current, focus: focus,
            library: library)
        }
        return PromptBrief.describe(imageAt: url, ownSystem: own, generation: choice.profile.generation, library: library)
      }
      let usedFamily = promptFamily(family, for: choice.model)
      if let focus { return PromptBrief.describe(imageAt: url, current: current, family: usedFamily, focus: focus, library: library) }
      return PromptBrief.describe(imageAt: url, family: usedFamily, library: library)
    }
  }

  /// The text from before the last operation, only while the fields still hold what it wrote.
  public func undoOffer(current: PromptPair) -> PromptPair? {
    guard let undo, undo.written == current else { return nil }
    return undo.before
  }

  public func clearUndo() {
    undo = nil
  }

  private func run(
    _ kind: Kind, current: PromptPair, asked: PromptPair? = nil, family: String?, withImages: Bool, ratio: String = "1:1",
    instructsAboutImages: Bool = false, request: (Choice, Bool) -> PromptRequest
  ) async -> PromptPair? {
    working = kind
    failure = nil
    note = nil
    defer { working = nil }
    await prepare()
    let task: LanguageModelTask = kind == .enhance ? .enhance : .describe
    let controlHasImages = withImages
    var withImages = withImages
    var found = resolve(task, family, LanguageModelNeeds(controlHasImages: controlHasImages, needsImages: withImages))
    // Enhance can do without the pictures; Generate cannot.
    var droppedImages = false
    if kind == .enhance, withImages, case .failure(.imagesNotSupported) = found {
      withImages = false
      droppedImages = true
      found = resolve(task, family, LanguageModelNeeds(controlHasImages: controlHasImages, needsImages: false))
    }
    let choice: Choice
    switch found {
    case .success(let chosen): choice = chosen
    case .failure(let error):
      failure = .model(error)
      return nil
    }
    if droppedImages { note = .imagesNotSent }
    if kind == .enhance, !instructsAboutImages, IdeogramMagicPrompt.families.contains(family ?? ""), let magic = choice.profile.magicPrompt, let respondWithAdapter {
      note = controlHasImages ? .magicPromptTextOnly : nil
      return await caption(current, idea: (asked ?? current).prompt, magic: magic, ratio: ratio, model: choice.model, respond: respondWithAdapter)
    }
    let request = request(choice, withImages)
    var raw: String
    do {
      raw = try await respond(request.prompt, request.images, request.options, choice.model)
    } catch {
      failure = .model(error)
      return nil
    }
    if let locked = request.locked {
      // The PUP answered for a prompt with a table of boxes: the user's boxes and ids go back in, or the answer is no answer.
      guard let reconciled = PupBoxes.reconcile(raw, locked: locked) else {
        failure = .emptyAnswer
        return nil
      }
      raw = reconciled
    }
    if Self.isServerIdeogram(family, choice.model), let text = IdeogramMagicPrompt.fieldText(from: raw) {
      return written(PromptPair(prompt: text, negative: current.negative), over: current)
    }
    guard let parsed = PromptBrief.parse(raw) else {
      failure = .emptyAnswer
      return nil
    }
    let usesNegative = library.family(family)?.negative == true
    return written(
      PromptPair(prompt: parsed.prompt, negative: usesNegative && !parsed.negative.isEmpty ? parsed.negative : current.negative),
      over: current)
  }

  /// Ideogram's magic prompt: a brief from the text, then the caption from the brief.
  private func caption(
    _ current: PromptPair, idea: String, magic: LanguageModelProfile.MagicPrompt, ratio: String, model: LanguageModelDescriptor,
    respond: RespondWithAdapter
  ) async -> PromptPair? {
    @Sendable func request(_ system: String, _ text: String) -> AdapterRequest {
      AdapterRequest(
        prompt: IdeogramMagicPrompt.userTurn(ratio: ratio, prompt: text),
        options: LanguageModelOptions(
          system: system, temperature: magic.temperature, topP: magic.topP, topK: magic.topK, maxTokens: magic.maxTokens))
    }
    let answer: String?
    do {
      answer = try await respond(
        magic.adapter, request(magic.briefSystem, idea),
        { IdeogramMagicPrompt.brief(from: $0).map { request(magic.captionSystem, $0) } }, model)
    } catch {
      failure = .model(error)
      return nil
    }
    guard let caption = answer.flatMap(IdeogramMagicPrompt.caption) else {
      failure = .emptyAnswer
      return nil
    }
    return written(PromptPair(prompt: IdeogramCaptionText.indented(caption), negative: current.negative), over: current)
  }

  /// A model of LM Studio's server, not of a folder.
  private static func isServer(_ model: LanguageModelDescriptor) -> Bool { model.path.hasPrefix(ServerModelList.idPrefix) }

  /// An Ideogram family and a model reached through a server: it gets the Family prompt, where a local model has the LoRA.
  private static func isServerIdeogram(_ family: String?, _ model: LanguageModelDescriptor) -> Bool {
    IdeogramMagicPrompt.families.contains(family ?? "") && isServer(model)
  }

  /// The family whose prompt the request uses: a prompt that is only for servers (Ideogram's) is left out for a local model,
  /// which then gets the generic one, as before.
  private func promptFamily(_ family: String?, for model: LanguageModelDescriptor) -> String? {
    library.family(family)?.serverOnly == true && !Self.isServer(model) ? nil : family
  }

  private func written(_ result: PromptPair, over current: PromptPair) -> PromptPair {
    undo = (before: current, written: result)
    return result
  }
}
