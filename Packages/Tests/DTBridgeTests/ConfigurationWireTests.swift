import DrawThingsClient
import Foundation
import HubKit
import Testing

@testable import DTBridge

/// The positions of the server's fields in `GenerationConfiguration`, read from the bytes: the app and the server's
/// schema must agree, whatever the Swift names say. `config.fbs` of the engine: snapback* at 188...196, then
/// `scheduler` at 198 and `seamless_tile` at 200 (DT Hub's server patch).
struct ConfigurationWireTests {
  /// Where the field of vtable position `slot` starts, or nil when the writer left it out (its default).
  private static func field(_ slot: Int, in data: Data) -> Int? {
    let bytes = [UInt8](data)
    func u16(_ at: Int) -> Int { Int(bytes[at]) | Int(bytes[at + 1]) << 8 }
    func u32(_ at: Int) -> Int { u16(at) | u16(at + 2) << 16 }
    let table = u32(0)
    let vtable = table - Int(Int32(bitPattern: UInt32(u32(table))))
    guard slot < u16(vtable), u16(vtable + slot) != 0 else { return nil }
    return table + u16(vtable + slot)
  }

  @Test func schedulerAndSeamlessSitAfterSnapback() throws {
    var configuration = JobMapper.request(for: SeamlessJobMapperTests.typicalJob()).configuration
    configuration.scheduler = 4
    configuration.seamlessTile = 3
    let data = try configuration.toFlatBufferData()

    #expect(Self.field(198, in: data).map { Int(data[$0]) } == 4)
    #expect(Self.field(200, in: data).map { Int(data[$0]) } == 3)
    // The engine's snapback fields: DT Hub never writes them, so the server keeps its defaults (off).
    for slot in [188, 190, 192, 194, 196] { #expect(Self.field(slot, in: data) == nil, "slot \(slot)") }
  }

  /// Ideogram 4.6 has a version of its own since the engine reads it natively; its latents are FLUX.2's.
  @Test func ideogram46HasTheLatentsOfFlux2() {
    #expect(ModelFamily.detect(from: "ideogram_4.6") == .flux2)
  }
}
