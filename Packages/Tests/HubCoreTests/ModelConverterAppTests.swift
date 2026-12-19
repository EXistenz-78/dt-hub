import Foundation
import Testing

@testable import HubCore

struct ModelConverterAppTests {
  private let fileManager = FileManager.default

  private func folder() throws -> URL {
    let url = fileManager.temporaryDirectory.appending(path: "mc-\(UUID().uuidString)", directoryHint: .isDirectory)
    try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  @Test func nothingIsFoundInEmptyOrMissingFolders() throws {
    let empty = try folder()
    defer { try? fileManager.removeItem(at: empty) }
    #expect(ModelConverterApp.installed(in: [empty, empty.appending(path: "missing")]) == nil)
  }

  @Test func theAppIsFoundInTheFirstFolderThatHasIt() throws {
    let empty = try folder()
    let applications = try folder()
    defer {
      try? fileManager.removeItem(at: empty)
      try? fileManager.removeItem(at: applications)
    }
    let app = applications.appending(path: "Model Converter.app", directoryHint: .isDirectory)
    try fileManager.createDirectory(at: app, withIntermediateDirectories: true)
    #expect(ModelConverterApp.installed(in: [empty, applications])?.path == app.path)
  }
}
