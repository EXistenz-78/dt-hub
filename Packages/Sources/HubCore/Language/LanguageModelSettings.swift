import Darwin
import Foundation

/// The language model's folder, choice and memory behavior (spec §9, §11).
public struct LanguageModelSettings: Equatable, Codable, Sendable {
  /// Where the models are (spec §9); by default a folder in DT Hub's Application Support, created when first needed.
  public var folder: String
  /// The folder of the model in use; empty until one is chosen.
  public var selectedModel: String
  /// Which family and use each installed LLM was given in Settings › LLM, by `LanguageModelDescriptor.name`.
  /// Entries of models not found now (an unmounted disk) are kept.
  public var assignments: [String: LanguageModelAssignment]
  /// Frees the language model from memory when RUN is pressed, so Draw Things has the room.
  public var freeAtRun: Bool
  /// Stops the managed Draw Things server before the language model loads, so it has the room
  /// (the image model is reloaded at the next RUN, which takes time). Only with the server DT
  /// Hub starts: DT has no call to unload a model from another server.
  public var freeImageModelForLanguageModel: Bool
  /// Minutes without use after which the language model is freed; 0 = never.
  public var idleMinutes: Int
  /// Where the language models come from: the folder (MLX, the default) or LM Studio's server on this Mac.
  public var backend: LanguageModelBackend
  /// LM Studio's OpenAI-compatible address (only this Mac is accepted, see `LMStudioAddress`).
  public var serverURL: String
  /// Server models the user said can read pictures, because the server does not say so.
  public var serverVisionModels: Set<String>
  /// Tokens added to `max_tokens` when a request may think, so the reasoning does not eat the answer (0 = none).
  public var serverThinkingTokens: Int
  /// The app that runs the server (LM Studio, Local Code…), opened when the server does not answer; empty = none.
  public var serverAppPath: String
  /// The server's models as last listed (name → reads pictures): what the plug-ins are told while the server is off
  /// and `serverAppPath` can start it.
  public var serverKnownModels: [String: Bool]

  public static var defaultFolder: String {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DT Hub/LLM", isDirectory: true).path
  }
  /// Macs with at least this much memory keep both models loaded unless told otherwise.
  public static let comfortableMemory: UInt64 = 64 * 1_073_741_824

  public init(
    folder: String = defaultFolder, selectedModel: String = "", freeAtRun: Bool = true,
    freeImageModelForLanguageModel: Bool = true, idleMinutes: Int = 10,
    assignments: [String: LanguageModelAssignment] = [:], backend: LanguageModelBackend = .folder,
    serverURL: String = LMStudioAddress.defaultURL, serverVisionModels: Set<String> = [],
    serverThinkingTokens: Int = defaultThinkingTokens, serverAppPath: String = "",
    serverKnownModels: [String: Bool] = [:]
  ) {
    self.serverAppPath = serverAppPath
    self.serverKnownModels = serverKnownModels
    self.backend = backend
    self.serverURL = serverURL
    self.serverVisionModels = serverVisionModels
    self.serverThinkingTokens = serverThinkingTokens
    self.assignments = assignments
    self.folder = folder
    self.selectedModel = selectedModel
    self.freeAtRun = freeAtRun
    self.freeImageModelForLanguageModel = freeImageModelForLanguageModel
    self.idleMinutes = idleMinutes
  }

  /// The memory options on by default only on Macs with less than 64 GB (decided with the
  /// user, 1 October 2026): from 64 GB up both models fit.
  public static func defaults(physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> LanguageModelSettings {
    let tight = physicalMemory < comfortableMemory
    return LanguageModelSettings(freeAtRun: tight, freeImageModelForLanguageModel: tight)
  }

  public static let idleRange = 0...240
  public static let defaultThinkingTokens = 8192
  public static let thinkingTokensRange = 0...32768

  /// The settings forced into their ranges.
  public func clamped() -> LanguageModelSettings {
    var copy = self
    copy.idleMinutes = min(max(idleMinutes, Self.idleRange.lowerBound), Self.idleRange.upperBound)
    copy.serverThinkingTokens = min(
      max(serverThinkingTokens, Self.thinkingTokensRange.lowerBound), Self.thinkingTokensRange.upperBound)
    return copy
  }

  /// Lenient: a missing field takes the default for this Mac.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    let fallback = Self.defaults()
    func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
      (try? container.decodeIfPresent(T.self, forKey: key)) ?? fallback
    }
    folder = value(.folder, fallback.folder)
    selectedModel = value(.selectedModel, fallback.selectedModel)
    freeAtRun = value(.freeAtRun, fallback.freeAtRun)
    freeImageModelForLanguageModel = value(.freeImageModelForLanguageModel, fallback.freeImageModelForLanguageModel)
    idleMinutes = value(.idleMinutes, fallback.idleMinutes)
    assignments = value(.assignments, [:])
    backend = value(.backend, .folder)
    serverURL = value(.serverURL, LMStudioAddress.defaultURL)
    serverVisionModels = value(.serverVisionModels, [])
    serverThinkingTokens = value(.serverThinkingTokens, Self.defaultThinkingTokens)
    serverAppPath = value(.serverAppPath, "")
    serverKnownModels = value(.serverKnownModels, [:])
  }
}

/// Where the language models come from, like `ServerMode` for Draw Things: one source at a time.
public enum LanguageModelBackend: String, Codable, CaseIterable, Identifiable, Sendable {
  /// A folder of MLX models loaded by DT Hub itself (the original way).
  case folder
  /// The OpenAI-compatible server of LM Studio, running on this Mac.
  case lmStudio

  public var id: String { rawValue }
}

/// Persists `LanguageModelSettings` in UserDefaults as JSON (spec §11).
public struct LanguageModelSettingsStore {
  private let defaults: UserDefaults
  static let key = "languageModel.settings"
  private let physicalMemory: UInt64

  public init(defaults: UserDefaults = .standard, physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) {
    self.defaults = defaults
    self.physicalMemory = physicalMemory
  }

  /// The saved settings; the defaults for this Mac's memory when nothing was saved.
  public func load() -> LanguageModelSettings {
    guard let data = defaults.data(forKey: Self.key),
      let settings = try? JSONDecoder().decode(LanguageModelSettings.self, from: data)
    else { return .defaults(physicalMemory: physicalMemory) }
    return settings.clamped()
  }

  public func save(_ settings: LanguageModelSettings) {
    defaults.set(try? JSONEncoder().encode(settings.clamped()), forKey: Self.key)
  }
}

/// Memory the system could give to a program right now.
public struct MemoryProbe: Sendable {
  public var availableBytes: @Sendable () -> Int64

  public init(availableBytes: @escaping @Sendable () -> Int64) {
    self.availableBytes = availableBytes
  }

  /// Free, inactive, speculative and purgeable pages: what the system hands out without
  /// pushing anything to disk.
  public static let live = MemoryProbe {
    var statistics = vm_statistics64()
    var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
    let result = withUnsafeMutablePointer(to: &statistics) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
      }
    }
    guard result == KERN_SUCCESS else { return Int64.max }
    let pages = UInt64(statistics.free_count) + UInt64(statistics.inactive_count)
      + UInt64(statistics.speculative_count) + UInt64(statistics.purgeable_count)
    return Int64(pages) * Int64(sysconf(_SC_PAGESIZE))
  }
}
