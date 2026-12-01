import Foundation
import Testing

@testable import HubCore

struct ModelFileSizesTests {
  @Test func aModelFileCountsItsTensorDataToo() throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sizes-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    try Data(count: 10).write(to: folder.appendingPathComponent("a.ckpt"))
    try Data(count: 10).write(to: folder.appendingPathComponent("b.ckpt"))
    try Data(count: 30).write(to: folder.appendingPathComponent("b.ckpt-tensordata"))
    #expect(ModelFileSizes.bytes(of: "a.ckpt", in: folder) == 10)
    #expect(ModelFileSizes.bytes(of: "b.ckpt", in: folder) == 40)
    #expect(ModelFileSizes.bytes(of: "missing.ckpt", in: folder) == nil)
    #expect(ModelFileSizes.bytes(of: "a.ckpt", in: nil) == nil)
    #expect(ModelFileSizes.bytes(of: "", in: folder) == nil)
    #expect(ModelFileSizes.bytes(of: "../a.ckpt", in: folder) == nil)
  }
}
