import Foundation
import Testing

@testable import HubKit

/// The scheduler as a field a pass of a pipeline, or a contribution, can set.
struct SchedulerFieldTests {
  private func overlay(_ value: JSONValue) -> FieldValue? { FieldOverlay(json: ["scheduler": value]).values[.scheduler] }

  @Test func aStepTakesTheSchedulerByNumberOrName() {
    #expect(overlay(.int(4)) == .int(4))
    #expect(overlay(.double(4)) == .int(4))
    #expect(overlay(.string("karras")) == .int(4))
    #expect(overlay(.string("SGM Uniform")) == .int(2))
    #expect(overlay(.string("Own")) == .int(0))
    #expect(overlay(.string("default")) == .int(0))
    #expect(overlay(.int(99)) == nil)
    #expect(overlay(.string("nope")) == nil)
    #expect(overlay(.bool(true)) == nil)
  }

  @Test func theSchedulerIsAppliedAndRead() {
    let after = FieldOverlay([.scheduler: .int(7)]).applied(to: GenerationFields())
    #expect(after.parameters.scheduler == .beta)
    #expect(after.value(of: .scheduler) == .int(7))
  }

  @Test func aSavedPipelineKeepsTheScheduler() throws {
    let step = PipelineStep(title: "a", fields: FieldOverlay([.scheduler: .int(5)]))
    let read = try JSONDecoder().decode(PipelineStep.self, from: JSONEncoder().encode(step))
    #expect(read.fields.values[.scheduler] == .int(5))
  }
}
