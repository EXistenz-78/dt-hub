import Foundation
import Testing

/// A type the app makes up (`UTType(exportedAs:)`) must be declared in its Info.plist: without the declaration a drop
/// that asks for it never matches, and nothing says so but a line in the system log.
struct ExportedTypesTests {
  static let root = LocalizationCatalogTests.appURL.deletingLastPathComponent()

  static func typesMadeUpByTheApp() throws -> [String] {
    let regex = try NSRegularExpression(pattern: #"UTType\(exportedAs:\s*"([^"]+)""#)
    return try LocalizationCatalogTests.appSwiftFiles().flatMap { url -> [String] in
      let source = try String(contentsOf: url, encoding: .utf8)
      return regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap { match in
        Range(match.range(at: 1), in: source).map { String(source[$0]) }
      }
    }
  }

  @Test func everyTypeTheAppMakesUpIsDeclaredWithWhatItConformsTo() throws {
    let data = try Data(contentsOf: Self.root.appendingPathComponent("Config/Info.plist"))
    let plist = try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    let declared = (plist["UTExportedTypeDeclarations"] as? [[String: Any]] ?? []).reduce(into: [String: [String]]()) {
      if let name = $1["UTTypeIdentifier"] as? String { $0[name] = $1["UTTypeConformsTo"] as? [String] ?? [] }
    }
    let used = try Self.typesMadeUpByTheApp()
    #expect(used.contains("com.dthub.snippet-id"), "the search for the types must find the snippet's")
    for type in used {
      #expect(declared[type]?.isEmpty == false, "\(type) is not declared in Config/Info.plist")
    }
  }
}
