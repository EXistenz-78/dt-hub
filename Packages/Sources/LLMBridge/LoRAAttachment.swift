import Foundation
import HubKit
import MLX
import MLXLMCommon
import MLXNN

/// Puts a LoRA saved by PEFT (Hugging Face) on a loaded Qwen3-VL and takes it off again. mlx-swift-lm's own loader reaches
/// only the text layers of these models; this one reaches the vision layers too.
enum LoRAAttachment {
  /// The module of mlx-swift-lm's Qwen3-VL that a `lora_A` tensor belongs to; nil for any other tensor.
  static func modulePath(forKey key: String) -> String? {
    let prefix = "base_model.model.model."
    let suffix = ".lora_A.weight"
    guard key.hasPrefix(prefix), key.hasSuffix(suffix) else { return nil }
    let stem = key.dropFirst(prefix.count).dropLast(suffix.count)
    if stem.hasPrefix("visual.") { return "vision_tower." + stem.dropFirst("visual.".count) }
    if stem.hasPrefix("language_model.") { return "language_model.model." + stem.dropFirst("language_model.".count) }
    return nil
  }

  /// Attaches the adapter of `folder` and says how many layers it covers. Everything is checked first: an adapter that does
  /// not fit the model throws and leaves it as it was.
  static func attach(folder: URL, to model: Module) throws -> Int {
    func refused(_ reason: String) -> LanguageModelError { .loadFailed("The LoRA does not fit this model: \(reason)") }
    let config =
      (try? JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("adapter_config.json"))))
      as? [String: Any]
    guard let rank = (config?["r"] as? NSNumber)?.floatValue, let alpha = (config?["lora_alpha"] as? NSNumber)?.floatValue,
      rank > 0
    else { throw refused("adapter_config.json has no r and lora_alpha.") }
    let weights = try MLX.loadArrays(url: folder.appendingPathComponent("adapter_model.safetensors"))
    let modules = Dictionary(model.namedModules(), uniquingKeysWith: { first, _ in first })
    var replacements: [(String, Module)] = []
    var parameters: [(String, MLXArray)] = []
    for (key, a) in weights {
      guard let name = modulePath(forKey: key) else { continue }
      guard let b = weights[key.replacingOccurrences(of: ".lora_A.", with: ".lora_B.")] else {
        throw refused("\(name) has no lora_B.")
      }
      guard let linear = modules[name] as? Linear else { throw refused("it has no layer \(name).") }
      let (outputs, inputs) = linear.shape
      guard a.ndim == 2, b.ndim == 2, a.dim(1) == inputs, b.dim(0) == outputs, a.dim(0) == b.dim(1) else {
        throw refused("the sizes of \(name) differ.")
      }
      replacements.append((name, LoRALinear.from(linear: linear, rank: a.dim(0), scale: alpha / rank)))
      parameters.append((name + ".lora_a", a.T.asType(.bfloat16)))
      parameters.append((name + ".lora_b", b.T.asType(.bfloat16)))
    }
    guard !replacements.isEmpty, replacements.count * 2 == weights.count else {
      throw refused("it holds weights this loader does not know.")
    }
    model.update(modules: ModuleChildren.unflattened(replacements))
    do {
      try model.update(parameters: ModuleParameters.unflattened(parameters), verify: .noUnusedKeys)
    } catch {
      detach(from: model)
      throw error
    }
    eval(parameters.map(\.1))
    model.invalidateCompiledTraces()
    return replacements.count
  }

  /// Gives every layer with an adapter its original back.
  static func detach(from model: Module) {
    let originals = model.namedModules().compactMap { name, module in
      (module as? LoRALayer).map { (name, $0.reverted()) }
    }
    guard !originals.isEmpty else { return }
    model.update(modules: ModuleChildren.unflattened(originals))
    model.invalidateCompiledTraces()
  }
}
