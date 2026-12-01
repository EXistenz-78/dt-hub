import HubKit
import Testing

@testable import DTBridge

struct ModelSwapRegistrationTests {
  /// The client keeps what is registered: a refiner that ran swapped as a main model must get its own files back.
  @Test func theRefinerIsAlwaysRegisteredWithItsOwnFiles() {
    var parameters = GenerationParameters.default
    parameters.advanced.refinerModel = "r.ckpt"
    let swap = ModelSwap(autoencoder: "v.ckpt")
    func registrations(_ job: GenerationJob) -> [String] {
      DrawThingsBackend.swapRegistrations(for: job).map { "\($0.model) \($0.swap?.autoencoder ?? "own")" }
    }
    let job = GenerationJob(prompt: "p", model: "m.ckpt", parameters: parameters, modelSwap: swap)
    #expect(registrations(job) == ["r.ckpt own", "m.ckpt v.ckpt"])
    parameters.advanced.refinerModel = "m.ckpt"
    #expect(registrations(GenerationJob(prompt: "p", model: "m.ckpt", parameters: parameters, modelSwap: swap)) == ["m.ckpt v.ckpt"])
    #expect(registrations(GenerationJob(prompt: "p", model: "m.ckpt", parameters: .default)) == ["m.ckpt own"])
  }
}
