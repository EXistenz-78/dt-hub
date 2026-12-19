import HubKit

/// Builds the batches of a RUN from what the Generation tab shows (spec §6): fields the
/// model's family does not use are left out, and so are LoRAs that are not usable. Advanced
/// fields the model does not use go back to their defaults; a refiner, upscaler or face
/// restorer the server does not list is left out; a Hires fix without a start size starts
/// from the model's native size, and is dropped when that is not smaller than the image. For Kandinsky ImageSR the
/// start image's strength is the `t` of its Creativity at the scale factor `startImageWindow` gives (`KandinskySR`).
public enum JobComposer {
  public static func batches(
    prompt: String, negativePrompt: String, model: String, family: String?,
    parameters: GenerationParameters, catalog: ModelCatalog, imageStrength: Double? = nil,
    moodboardCount: Int = 0, maskSettings: MaskSettings? = nil, seamlessTile: SeamlessTile? = nil,
    startImageResampling: Resampling? = nil, modelSwap: ModelSwap? = nil,
    startImageWindow: PluginImageWindow? = nil,
    randomSeed draw: () -> UInt32 = { UInt32.random(in: .min ... .max) }
  ) -> [GenerationJob] {
    let traits = FamilyTraits.of(family)
    var sent = parameters
    sent.loras = parameters.loras.filter { catalog.status(of: $0, family: family) == .usable }
    if !traits.usesShift { sent.cfgZeroStar = false }
    // MiniMax H3 Image was distilled on its own sigma grid. The engine applies Shift to it since 0d7ed531; DT Hub
    // keeps sending the grid as trained.
    if family == "minimax_h3_image" {
      sent.shift = 1
      sent.resolutionDependentShift = false
    }
    sent.advanced = advanced(parameters, model: catalog.model(forFile: model), catalog: catalog)
    let videoInfo = VideoFamilies.info(for: family)
    if let videoInfo {
      sent.video = parameters.video.clamped(for: videoInfo)
      sent.batchSize = 1
      // A target that no longer matches the size never crops.
      if parameters.activeVideoOutput == nil {
        sent.video.outputWidth = nil
        sent.video.outputHeight = nil
      }
      if !videoInfo.usesAudioShift { sent.video.shiftForAudio = VideoParameters.default.shiftForAudio }
      if !videoInfo.usesAccelerators {
        sent.video.usesSolAttention = false
        sent.advanced.teaCache = false
      }
    } else {
      sent.video = .default
    }
    // Video models have no inpainting: a mask on the Control tab never reaches their jobs.
    let maskSettings = videoInfo == nil ? maskSettings : nil
    let editFiles = Set(catalog.loras.filter { $0.category == "edit" }.map(\.file))
    let editLoRAs = sent.loras.map(\.file).filter { editFiles.contains($0) }
    let negative = traits.usesNegativePrompt ? negativePrompt : ""
    // Kandinsky ImageSR reads only its baked noise levels: the strength is the Creativity's `t`, never the tab's.
    var strength = imageStrength
    var scaleFactor: Int?
    if family == KandinskySR.family, imageStrength != nil {
      let baked = KandinskySR.strength(
        creativity: sent.advanced.creativity, window: startImageWindow, targetWidth: sent.width,
        targetHeight: sent.height)
      strength = baked.t
      scaleFactor = baked.factor.rawValue
    }
    return sent.batchesForRun(randomSeed: draw).map {
      GenerationJob(
        prompt: prompt, negativePrompt: negative, model: model, parameters: $0, imageStrength: strength,
        moodboardCount: moodboardCount, maskSettings: maskSettings, videoFPS: videoInfo?.framesPerSecond,
        editLoRAFiles: editLoRAs.isEmpty ? nil : editLoRAs, seamlessTile: seamlessTile,
        startImageResampling: startImageResampling, modelSwap: modelSwap.flatMap { $0.isEmpty ? nil : $0 },
        scaleFactor: scaleFactor)
    }
  }

  /// Whether the automatic strength is the edit model's 100%: edit models, and video models, whose image-to-video
  /// starts from the image with strength 1 (a partial denoise would not follow it).
  public static func usesFullStrength(editModel: Bool, family: String?) -> Bool {
    editModel || VideoFamilies.isEnabled(family)
  }

  static func advanced(_ parameters: GenerationParameters, model: CatalogModel?, catalog: ModelCatalog)
    -> AdvancedParameters
  {
    var advanced = parameters.advanced
    for field in AdvancedField.allCases where !field.isShown(for: model, sampler: parameters.sampler) {
      advanced.reset(field)
    }
    // SeedVR2 past 2896×2896 crashes the server unless it decodes in tiles (`SeedVR2Limits`).
    if SeedVR2Limits.needsTiledDecoding(family: model?.family, width: parameters.width, height: parameters.height) {
      advanced.tiledDecoding = true
    }
    if !advanced.refinerModel.isEmpty, catalog.model(forFile: advanced.refinerModel) == nil {
      advanced.reset(.refiner)
    }
    if !advanced.upscaler.isEmpty, !catalog.upscalers.contains(advanced.upscaler) { advanced.reset(.upscaler) }
    if !advanced.faceRestoration.isEmpty, !catalog.faceRestorers.contains(advanced.faceRestoration) {
      advanced.reset(.faceRestoration)
    }
    if advanced.hiresFix {
      // One factor for both sides: the start keeps the image's proportions, its long side at
      // most the native size.
      let native = model?.capabilities.nativeSize ?? 512
      let factor = min(1, Double(native) / Double(max(parameters.width, parameters.height)))
      if advanced.hiresFixWidth == 0 { advanced.hiresFixWidth = GenerationParameters.snap(Double(parameters.width) * factor) }
      if advanced.hiresFixHeight == 0 { advanced.hiresFixHeight = GenerationParameters.snap(Double(parameters.height) * factor) }
      if advanced.hiresFixWidth >= parameters.width, advanced.hiresFixHeight >= parameters.height {
        advanced.reset(.hiresFix)
      }
    }
    return advanced
  }
}
