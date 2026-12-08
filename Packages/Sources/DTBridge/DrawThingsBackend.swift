import DrawThingsClient
import Foundation
import HubKit

/// `GenerationBackend` over the Draw Things gRPC server, through DrawThings-Swift.
public actor DrawThingsBackend: GenerationBackend {
  private let endpoint: ServerEndpoint
  private let options: ConnectionOptions
  /// Called each time a gRPC client is created; lets tests count them.
  /// Whether to make the float images of the results; read at each RUN.
  private nonisolated let wantsFloat: @Sendable () -> Bool
  private let onNewClient: @Sendable () -> Void
  /// Created on demand and dropped after a failed check: a client that could not connect
  /// retries on its own with a backoff that grows to 2 minutes, failing every call meanwhile,
  /// so a fresh one per check keeps reconnection within one check interval (spec §10).
  private var service: DrawThingsService?
  /// The models Draw Things published after the snapshot this app carries; nil in the tests.
  private let communityModels: LiveModelList?
  /// The Official list (the models of the Draw Things app) and the Uncurated one: with DT+ the cloud runs them too.
  private let officialModels: LiveModelList?
  /// The files the server has (from the last echo): their specification is the server's, not one of the lists'.
  private var installedFiles: Set<String> = []
  /// The specifications a swap replaced in the current client.
  private var originals = ModelSpecOriginals()
  /// DT+ is on: the models of Draw Things' lists that are not on the server are listed too, for the cloud.
  private let includeRemoteModels: Bool
  private let uncuratedModels: LiveModelList?
  /// What the cloud has: with DT+ the menu lists only its models, and its LoRAs join the local ones.
  private let cloud: CloudCatalog?
  /// The `DTH_` cards of the server DT Hub starts; nil for any other server.
  private let localCards: LocalCards?

  /// - Parameters:
  ///   - useTLS: the Draw Things API server uses TLS by default (spec §5).
  ///   - sharedSecret: sent with every request when the server requires one.
  ///   - localCards: the cards of the models folder, for the server DT Hub starts.
  public init(
    host: String, port: Int, useTLS: Bool, sharedSecret: String?, includeRemoteModels: Bool = false,
    localCards: LocalCards? = nil, wantsFloat: @escaping @Sendable () -> Bool = { false }
  ) {
    self.init(
      host: host, port: port, useTLS: useTLS, sharedSecret: sharedSecret, communityModels: .community,
      includeRemoteModels: includeRemoteModels, uncuratedModels: .uncurated, officialModels: .official, cloud: .shared,
      localCards: localCards, wantsFloat: wantsFloat) {}
  }

  /// The ceiling of a request or reply: 1 GiB. The default (256 MiB) stops an image-to-image or an
  /// inpaint at about 6600 pixels a side (the image is sent as an uncompressed 16-bit tensor).
  static let maxMessageBytes = 1024 * 1024 * 1024

  init(
    host: String, port: Int, useTLS: Bool, sharedSecret: String?, communityModels: LiveModelList? = nil,
    includeRemoteModels: Bool = false, uncuratedModels: LiveModelList? = nil, officialModels: LiveModelList? = nil,
    cloud: CloudCatalog? = nil, localCards: LocalCards? = nil,
    wantsFloat: @escaping @Sendable () -> Bool = { false },
    onNewClient: @escaping @Sendable () -> Void
  ) {
    self.communityModels = communityModels
    self.includeRemoteModels = includeRemoteModels
    self.uncuratedModels = uncuratedModels
    self.officialModels = officialModels
    self.cloud = cloud
    self.localCards = localCards
    endpoint = ServerEndpoint(host: host, port: port)
    options = ConnectionOptions(
      security: useTLS ? .tls() : .plaintext,
      sharedSecret: sharedSecret,
      maxMessageBytes: Self.maxMessageBytes,
      // The echo doubles as the connection check: fail fast instead of the 30 s default.
      requestTimeout: .seconds(5),
      // The package's own remote list is left off: it would be re-fetched for every unknown file while offline.
      // Official models newer than the bundled snapshot come from `LiveModelList`, downloaded once and kept on disk.
      modelSpecs: .bundled)
    self.wantsFloat = wantsFloat
    self.onNewClient = onNewClient
  }

  /// The Update of the Models tab. Models ask the server for its built-in cards and the public lists (Community, then
  /// Official, then Uncurated) as they are now; LoRAs need neither.
  public func updateCards(_ kind: DTHCardKind, sources: DTHSources) async throws -> DTHUpdate.Outcome {
    guard kind == .models else { return try DTHUpdate.run(kind, sources: sources, server: [:], lists: [:]) }
    let service = currentService()
    let reply: EchoReply
    do {
      reply = try await service.echo(name: "DT Hub")
    } catch {
      discard(service)
      throw BackendError.unreachable(error.localizedDescription)
    }
    var lists: [String: Data] = [:]
    for list in [communityModels, officialModels, uncuratedModels] {
      guard let list else { continue }
      lists.merge(await list.refreshedSpecs()) { first, _ in first }
    }
    return try DTHUpdate.run(kind, sources: sources, server: LiveModelList.parse(reply.override.models), lists: lists)
  }

  public func fetchCatalog() async throws -> ModelCatalog {
    let service = currentService()
    let reply: EchoReply
    do {
      reply = try await service.echo(name: "DT Hub")
    } catch {
      discard(service)
      if case DrawThingsError.unauthenticated = error { throw BackendError.unauthorized }
      throw BackendError.unreachable(error.localizedDescription)
    }
    // The models released after the bundled snapshot: registered, they are listed and their requests carry the
    // right specification.
    installedFiles = Set(reply.files)
    let live: [String: Data] = await communityModels?.specs() ?? [:]
    if let localCards {
      await registerLocalCards(localCards, reply: reply, community: live, on: service)
    } else if !live.isEmpty {
      await service.modelSpecs.register(Self.specs(toRegisterFor: reply.files, live: live))
    }
    // The bundled video specs, only for the files nobody (the server, the lists) describes.
    var described: Set<String> = []
    for file in reply.files where VideoModelSpecs.byFile[file] != nil {
      if await service.modelSpecs.spec(for: file) != nil { described.insert(file) }
    }
    let bundled = Self.bundledSpecs(toRegisterFor: reply.files, described: described)
    if !bundled.isEmpty { await service.modelSpecs.register(bundled) }
    var specs: [String: ModelSpecInfo] = [:]
    for file in reply.files {
      var json = originals.spec(for: file)
      if json == nil { json = await service.modelSpecs.spec(for: file)?.json }
      if let json { specs[file] = CatalogBuilder.specInfo(json: json, file: file) }
    }
    var loraMetadata = reply.override.loras
    if let localCards {
      loraMetadata = LocalCards.loraMetadata(echo: loraMetadata, cards: localCards.cards(.loras))
    }
    let catalog = CatalogBuilder.build(files: reply.files, modelSpecs: specs, loraMetadata: loraMetadata)
    guard includeRemoteModels else { return catalog }
    // Official first, then Community (`live`), then Uncurated: a file in two lists keeps the description of the first.
    let official: [String: Data] = await officialModels?.specs() ?? [:]
    let uncurated: [String: Data] = await uncuratedModels?.specs() ?? [:]
    let remote = VideoModelSpecs.filling(
      uncurated.merging(live) { _, community in community }.merging(official) { _, official in official })
    let sources = CatalogBuilder.sources(
      official: official, community: live, uncurated: uncurated, bundled: Set(VideoModelSpecs.byFile.keys))
    // The cloud's own list: only what it can run. Without it (never reached, nothing saved) every model of the lists.
    if let cloudFiles = await cloud?.files() {
      let cloudLoRAs = await cloud?.loras() ?? []
      return CatalogBuilder.cloudCatalog(
        local: catalog, specs: remote, sources: sources, deprecated: await officialModels?.deprecated() ?? [],
        cloudFiles: cloudFiles, cloudLoRAs: cloudLoRAs)
    }
    return CatalogBuilder.addingRemoteModels(to: catalog, live: remote, sources: sources)
  }

  /// The server DT Hub starts: its models are described by the `DTH_` cards, not by the public lists. The first launch
  /// also completes the cards here, with the server's answer.
  private func registerLocalCards(
    _ localCards: LocalCards, reply: EchoReply, community: [String: Data], on service: DrawThingsService
  ) async {
    let server = LiveModelList.parse(reply.override.models)
    let said: [DTHCardKind: [String: Data]] = [.models: server, .loras: LiveModelList.parse(reply.override.loras)]
    if DTHImport.isPending(localCards.folder) {
      try? DTHImport.complete(
        folder: localCards.folder, files: reply.files, server: said, lists: await publicLists(community: community))
    }
    try? DTHImport.refresh(folder: localCards.folder, server: said)
    // A swapped model keeps what its job registered.
    let files = reply.files.filter { originals.spec(for: $0) == nil }
    await service.modelSpecs.register(
      LocalCards.registrations(files: files, cards: localCards.cards(.models), server: server))
  }

  /// Community, then the Official and Uncurated lists if they are already on disk (they are only downloaded for DT+).
  private func publicLists(community: [String: Data]) async -> [String: Data] {
    guard !community.isEmpty else { return [:] }
    func saved(_ name: String, _ parse: (Data) -> [String: Data]) -> [String: Data] {
      (try? Data(contentsOf: CachedDownload.supportFile(name))).map(parse) ?? [:]
    }
    return community
      .merging(saved("official-models-list.json", LiveModelList.parseOfficial)) { first, _ in first }
      // Uncurated: its cache keeps an old name.
      .merging(saved("community-models-list.json", LiveModelList.parse)) { first, _ in first }
  }

  /// The LoRAs of a job with their local cards. Registered again every time: the user's edit category can change
  /// between two jobs.
  private func registerLocalLoRASpecs(_ files: [String], edit: Set<String>, on service: DrawThingsService) async {
    guard let localCards, !files.isEmpty else { return }
    let specs = localCards.loraSpecs(for: files, edit: edit)
    if !specs.isEmpty { await service.modelSpecs.register(specs) }
  }

  /// What to register for a job: a refiner with its own files (it may have been swapped as the main model of an
  /// earlier job), then the model with the job's.
  static func swapRegistrations(for job: GenerationJob) -> [(model: String, swap: ModelSwap?)] {
    let refiner = job.parameters.advanced.refinerModel
    let own: [(model: String, swap: ModelSwap?)] = refiner.isEmpty || refiner == job.model ? [] : [(refiner, nil)]
    return own + [(job.model, job.modelSwap)]
  }

  /// The model's specification with the job's other files, or the original again for a model replaced before. Last of
  /// the registrations: it wins over them.
  private func registerModelSwap(_ swap: ModelSwap?, for model: String, on service: DrawThingsService) async {
    let current = await service.modelSpecs.spec(for: model)?.json
    guard let json = originals.toRegister(model, current: current, swap: swap), let spec = ModelSpec(json: json) else {
      return
    }
    await service.modelSpecs.register([spec])
  }

  /// A model the server's folder does not have (DT+): its specification goes with the request, so the cloud knows it.
  private func registerRemoteSpec(for file: String, loras lorasFiles: [String], on service: DrawThingsService) async {
    guard includeRemoteModels else { return }
    // A model the server has is described by the server (its echo): the lists' specifications, thinner for the
    // Official ones, must not replace it.
    var json: Data?
    if Self.shouldRegisterRemoteSpec(for: file, installed: installedFiles) {
      json = (await officialModels?.specs() ?? [:])[file]
      if json == nil { json = (await communityModels?.specs() ?? [:])[file] }
      if json == nil { json = (await uncuratedModels?.specs() ?? [:])[file] }
    }
    // A video model that neither the server nor the service describes (installed or not) gets the bundled spec.
    if json == nil, let bundled = VideoModelSpecs.data(for: file), await service.modelSpecs.spec(for: file) == nil {
      json = bundled
    }
    var specs = [json.flatMap { ModelSpec(json: $0) }].compactMap { $0 }
    // The cloud's LoRAs with their official description (otherwise the override would carry a minimal one).
    if !lorasFiles.isEmpty, let cloudLoRAs = await cloud?.loraSpecs() {
      specs += lorasFiles.compactMap { cloudLoRAs[$0].flatMap { ModelSpec(json: $0) } }
    }
    if !specs.isEmpty { await service.modelSpecs.register(specs) }
  }

  /// Only a model the server does not have (it runs in the cloud) carries its specification from a list.
  static func shouldRegisterRemoteSpec(for file: String, installed: Set<String>) -> Bool { !installed.contains(file) }

  /// The specifications of the live list for the files the server has.
  static func specs(toRegisterFor files: [String], live: [String: Data]) -> [ModelSpec] {
    files.compactMap { live[$0] }.compactMap { ModelSpec(json: $0) }
  }

  /// The bundled specs of the video files that nothing describes yet (`described`: the files the service already has a
  /// spec for); a spec of the server or of a list is never replaced.
  static func bundledSpecs(toRegisterFor files: [String], described: Set<String>) -> [ModelSpec] {
    files.filter { !described.contains($0) }.compactMap { VideoModelSpecs.data(for: $0) }.compactMap { ModelSpec(json: $0) }
  }

  public nonisolated func generate(_ job: GenerationJob, inputs: GenerationInputs) -> AsyncThrowingStream<GenerationUpdate, any Error> {
    AsyncThrowingStream { continuation in
      let task = Task {
        do {
          let service = await self.currentService()
          await self.registerRemoteSpec(for: job.model, loras: job.parameters.loras.map(\.file), on: service)
          await self.registerLocalLoRASpecs(
            job.parameters.loras.map(\.file), edit: Set(job.editLoRAFiles ?? []), on: service)
          for entry in Self.swapRegistrations(for: job) {
            await self.registerModelSwap(entry.swap, for: entry.model, on: service)
          }
          // The actor's state, read before the events come in.
          let runsLocally = await self.runsLocally(job.model)
          let hires = job.parameters.advanced.hiresFix ? job.parameters.advanced.hiresFixStrength : nil
          let request = try JobMapper.request(for: job, inputs: inputs)
          func update(for event: GenerationEvent) throws -> GenerationUpdate? {
            try JobMapper.update(
              for: event, expected: job.parameters.batchSize, videoFPS: job.videoFPS, runsLocally: runsLocally,
              requestedFrames: job.parameters.video.numFrames, hiresFixStrength: hires)
          }
          if let fps = job.videoFPS {
            // A video: one retry when nothing arrived, a partial clip when the stream fails after some frames.
            let partial = try await VideoStreamTools.consume(
              open: { service.stream(request) }, framesPerSecond: fps
            ) { event in
              if let update = try update(for: event) { continuation.yield(update) }
            }
            if let partial { continuation.yield(.finishedVideo(partial)) }
          } else {
            let floats = self.wantsFloat()
            for try await event in service.stream(request) {
              if floats, let images = JobMapper.floatImages(for: event, expected: job.parameters.batchSize, videoFPS: nil) {
                continuation.yield(.floatImages(images))
              }
              if let update = try update(for: event) { continuation.yield(update) }
            }
          }
          continuation.finish()
        } catch {
          continuation.finish(throwing: JobMapper.backendError(for: error))
        }
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  /// The model's files are on the server (otherwise the cloud runs it).
  private func runsLocally(_ model: String) -> Bool { installedFiles.contains(model) }

  public func shutdown() async {
    await service?.shutdown()
    service = nil
  }

  private func currentService() -> DrawThingsService {
    if let service { return service }
    let created = DrawThingsService(endpoint: endpoint, options: options)
    service = created
    originals = ModelSpecOriginals()
    onNewClient()
    return created
  }

  /// Forgets a failed client; its shutdown runs on its own so the check is not held up.
  private func discard(_ failed: DrawThingsService) {
    if service === failed { service = nil }
    Task { await failed.shutdown() }
  }
}
