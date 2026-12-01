/// Sizes SeedVR2 cannot decode in one piece on the Draw Things server. Its VAE decoder upsamples a
/// (width/2 × height/2 × 1024) tensor and views it as (width × height × 256): the view's stride is a 32-bit `int` in
/// ccv, so past 2^31 − 1 elements it wraps and the server aborts (assertion in `ccv_nnc_tensor_symbol_alias_new`,
/// signal 6). Measured: 2880×2880 runs, larger sizes crash. Tiled decoding keeps each tile far below (tiles are at most
/// 2048×2048).
public enum SeedVR2Limits {
  /// The most values a 32-bit size holds (the decoder's width × height × 256, the encoder's width × height × 128).
  static let maxDecoderElements = Int(Int32.max)

  /// Whether a SeedVR2 image of this size must be decoded in tiles. False for any other family.
  public static func needsTiledDecoding(family: String?, width: Int, height: Int) -> Bool {
    guard let family, ModelSelection.seedVR2Families.contains(family) else { return false }
    return width * height * 256 > maxDecoderElements
  }

  /// Whether a SeedVR2 image of this size runs only on DT Hub's custom server. The encoder's first layer holds
  /// width × height × 128 values: past 2^31 − 1 (16,777,215 pixels) the graph's 32-bit sizes wrap and the server writes
  /// only the top of the image; the rest comes out of old memory, blurred and shifted, with no error (measured at
  /// 4416×4416 and 5184×5184: the line falls exactly at pixel 2^24). The custom server encodes such images in tiles.
  public static func needsCustomServer(family: String?, width: Int, height: Int) -> Bool {
    guard let family, ModelSelection.seedVR2Families.contains(family) else { return false }
    return width * height * 128 > maxDecoderElements
  }
}

