import Foundation
import Testing

@testable import Refocus

@Suite("RFSaver")
struct RFSaverTests {
  private func folder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("rfsv-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func theNumberIsOneMoreThanTheHighestOfThatPrefix() throws {
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    for name in ["Refocus 001.png", "Refocus 003.png", "Other 009.png", "Refocus.png"] {
      try Data().write(to: place.appendingPathComponent(name))
    }
    #expect(RFSaver.nextURL(prefix: "Refocus ", in: place).lastPathComponent == "Refocus 004.png")
    #expect(RFSaver.nextURL(prefix: "Nothing ", in: place).lastPathComponent == "Nothing 001.png")
  }

  @Test func savingWritesThePNGAndNeverOverwrites() throws {
    let place = try folder()
    defer { try? FileManager.default.removeItem(at: place) }
    let first = try RFSaver.saveToDesktop(Data("a".utf8), in: place)
    let second = try RFSaver.saveToDesktop(Data("b".utf8), in: place)
    #expect(first.lastPathComponent == "Refocus 001.png" && second.lastPathComponent == "Refocus 002.png")
    #expect(try Data(contentsOf: first) == Data("a".utf8))
  }

  @Test func aMissingFolderThrows() {
    let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString)")
    #expect(throws: (any Error).self) { try RFSaver.saveToDesktop(Data("a".utf8), in: missing) }
  }
}
