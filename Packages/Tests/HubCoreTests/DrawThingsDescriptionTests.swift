import CoreGraphics
import Foundation
import HubKit
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import HubCore

/// A picture that Draw Things wrote with its "Description" only (XMP `dc:description`), no "UserComment".
struct DrawThingsDescriptionTests {
  func picture(description: String) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("dt-description-\(UUID()).png")
    let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    let properties: [CFString: Any] = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: description]]
    CGImageDestinationAddImage(destination, testImage(), properties as CFDictionary)
    #expect(CGImageDestinationFinalize(destination))
    return url
  }

  static let parameters =
    "Steps: 13, Sampler: Euler A Trailing, Guidance Scale: 1.0, Seed: 2731825373, Size: 1088x1344, Model: krea_2_turbo_q8p.ckpt, Strength: 1.0, Seed Mode: Scale Alike, Shift: 7.513239, CLIP Skip: 2, Refiner: wan_v2.2_a14b_lne_i2v_q8p.ckpt, Refiner Start: 15 %, LoRA1 Model: first_lora_f16.ckpt, LoRA1 Weight: 1.0, LoRA2 Model: second_lora_f16.ckpt, LoRA2 Weight: 0.8"

  @Test func readsPromptAndParametersFromTheDescription() throws {
    let job = try #require(PNGImageStore.job(in: picture(description: "a green crocodile, in a swamp\n" + Self.parameters)))
    #expect(job.prompt == "a green crocodile, in a swamp")
    #expect(job.negativePrompt == "")
    #expect(job.model == "krea_2_turbo_q8p.ckpt")
    #expect(job.imageStrength == 1)
    let p = job.parameters
    #expect(p.width == 1088 && p.height == 1344)
    #expect(p.steps == 13)
    #expect(p.sampler == .eulerATrailing)
    #expect(p.guidanceScale == 1)
    #expect(p.seed == 2_731_825_373 && !p.randomSeed)
    #expect(p.shift == 7.513239 && !p.resolutionDependentShift)
    #expect(p.advanced.clipSkip == 2)
    #expect(p.advanced.refinerModel == "wan_v2.2_a14b_lne_i2v_q8p.ckpt")
    #expect(p.advanced.refinerStart == 0.15)
    #expect(p.loras.map(\.file) == ["first_lora_f16.ckpt", "second_lora_f16.ckpt"])
    #expect(p.loras.map(\.weight) == [1, 0.8])
  }

  @Test func readsAMultilinePromptAndTheNegativeOne() throws {
    let text = "first line\nsecond line\n-blurry, lowres\n" + Self.parameters
    let job = try #require(PNGImageStore.job(in: picture(description: text)))
    #expect(job.prompt == "first line\nsecond line")
    #expect(job.negativePrompt == "blurry, lowres")
  }

  @Test func readsTheLoRANamesDTHubWrites() throws {
    let text = "a fox\nSteps: 8, Size: 512x512, Model: m.ckpt, LoRA Model: a.ckpt, LoRA Weight: 0.5, LoRA Model: b.ckpt, LoRA Weight: 0.7"
    let job = try #require(PNGImageStore.job(in: picture(description: text)))
    #expect(job.parameters.loras.map(\.file) == ["a.ckpt", "b.ckpt"])
    #expect(job.parameters.loras.map(\.weight) == [0.5, 0.7])
  }

  @Test func aDescriptionThatIsOnlyTextIsNotAJob() throws {
    #expect(PNGImageStore.job(in: try picture(description: "a holiday photo\nSteps: to the beach")) == nil)
    #expect(PNGImageStore.job(in: try picture(description: "just a caption")) == nil)
  }
}
