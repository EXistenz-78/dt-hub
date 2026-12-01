/// Another text encoder or VAE for a model's job, instead of the ones its specification names. Nil keeps the original.
public struct ModelSwap: Codable, Equatable, Sendable {
  public var textEncoder: String?
  public var autoencoder: String?

  public init(textEncoder: String? = nil, autoencoder: String? = nil) {
    self.textEncoder = textEncoder
    self.autoencoder = autoencoder
  }

  public var isEmpty: Bool { textEncoder == nil && autoencoder == nil }
}
