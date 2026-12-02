import Foundation
import HubKit
import Security
import Testing

@testable import HubCore

/// The team check of a plug-in downloaded from the repository.
struct PluginSignatureTests {
  static let team = "ABCDE12345"

  /// A plug-in bundle with a real executable (a copy of `/usr/bin/true`), signed ad hoc: a valid signature, but no team.
  static func adHocBundle() throws -> URL {
    let bundle = try PluginFixture.bundle(in: PluginFixture.folder(), id: "com.example.adhoc")
    let plist = bundle.appendingPathComponent("Contents/Info.plist")
    var info = try PropertyListSerialization.propertyList(from: Data(contentsOf: plist), format: nil) as! [String: Any]
    info["CFBundleExecutable"] = "P"
    try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: plist)
    let macOS = bundle.appendingPathComponent("Contents/MacOS")
    try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: macOS.appendingPathComponent("P"))
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
    process.arguments = ["--force", "--sign", "-", bundle.path]
    process.standardError = FileHandle.nullDevice
    try process.run()
    process.waitUntilExit()
    #expect(process.terminationStatus == 0)
    return bundle
  }

  @Test func theRequirementNamesTheTeam() {
    #expect(
      PluginSignature.requirement(teamID: Self.team)
        == "anchor apple generic and certificate leaf[subject.OU] = \"ABCDE12345\"")
    var requirement: SecRequirement?
    #expect(
      SecRequirementCreateWithString(PluginSignature.requirement(teamID: Self.team) as CFString, [], &requirement)
        == errSecSuccess)
  }

  @Test func anUnsignedBundleIsRefused() throws {
    let bundle = try PluginFixture.bundle(in: PluginFixture.folder())
    #expect(PluginSignature.verify(bundle, teamID: Self.team) == .pluginSignature)
  }

  @Test func anAdHocSignedBundleIsRefused() throws {
    let bundle = try Self.adHocBundle()
    // The signature itself holds: what is missing is the team.
    var code: SecStaticCode?
    #expect(SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess)
    #expect(SecStaticCodeCheckValidity(code!, SecCSFlags(rawValue: kSecCSStrictValidate), nil) == errSecSuccess)
    #expect(PluginSignature.teamID(of: code!) == nil)
    #expect(PluginSignature.verify(bundle, teamID: Self.team) == .pluginSignature)
  }

  @Test func anAppWithoutATeamAcceptsNothing() throws {
    let bundle = try Self.adHocBundle()
    #expect(PluginSignature.verify(bundle, teamID: nil) == .noTeamSignature)
    // Something that is not a team identifier is never put in a requirement.
    #expect(PluginSignature.verify(bundle, teamID: "X\" or true") == .noTeamSignature)
    #expect(PluginSignature.verify(bundle, teamID: "") == .noTeamSignature)
  }

  @Test func teamIdentifiersAreTenLettersOrDigits() {
    #expect(PluginSignature.isTeamID("ABCDE12345"))
    #expect(!PluginSignature.isTeamID("abcde12345"))
    #expect(!PluginSignature.isTeamID("ABCDE1234"))
    #expect(!PluginSignature.isTeamID("ABCDE 2345"))
  }

  @Test func theInstallerRefusesAndRemovesARefusedPlugin() async {
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("PluginSignatureTests-\(UUID().uuidString)")
    let item = UpdateInstallerTests.item()
    let installer = UpdateInstallerTests().installer(verifyPlugin: { PluginSignature.verify($0, teamID: Self.team) })
    await #expect(throws: UpdateError.pluginSignature) {
      _ = try await installer.fetchBundle(
        item, manifest: UpdateInstallerTests.manifest(item), base: ReleaseManifestTests.base, work: work,
        progress: { _ in })
    }
    let left = (try? FileManager.default.subpathsOfDirectory(atPath: work.path)) ?? []
    #expect(!left.contains { $0.hasSuffix(".dthubplugin") })
  }
}

/// A refused download, from the repository card or the update window, leaves the plug-in that was installed in its place.
@MainActor
struct PluginSignatureInstallTests {
  @MainActor struct Scene {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("PluginSignatureInstall-\(UUID().uuidString)")
    let folder: PluginFolder
    let controller: UpdateController

    init(verifyPlugin: @escaping @Sendable (URL) async -> UpdateError?) throws {
      let folder = PluginFolder(root: root.appendingPathComponent("plugins"))
      self.folder = folder
      // Plug-in A 1 installed; the release offers A 2.
      let old = try PluginFixture.bundle(in: root.appendingPathComponent("old"), id: "a", version: "1")
      try folder.install(old, info: PluginBundleReader.read(old))
      let release = UpdateControllerTests.manifest(app: "0.9.0")
      let checker = UpdateChecker(fetch: { _ in .ok(release) })
      let installer = UpdateInstaller(
        download: { _, destination, _ in try Data().write(to: destination) },
        unzip: { zip, unzipped in
          let id = String(zip.lastPathComponent.prefix(1)).lowercased()
          try UpdateInstallerTests.makeBundle(
            in: unzipped, name: zip.lastPathComponent.replacingOccurrences(of: ".zip", with: ""), identifier: id,
            version: "2")
        },
        sha256: { _ in UpdateControllerTests.sha }, verifyPlugin: verifyPlugin)
      controller = UpdateController(
        checker: checker, installer: installer, replacer: AppReplacer(verifySignature: { _ in true }, trash: { _ in }),
        settings: UpdateSettings(defaults: UpdateSettingsTests.defaults()), appVersion: "0.9.0",
        appURL: root.appendingPathComponent("DT Hub.app"), appIdentifier: "com.exiztenz.DTHub",
        installedPlugins: {
          Dictionary(uniqueKeysWithValues: folder.scan().compactMap(\.info).map { ($0.identifier, $0.version) })
        },
        installPlugin: { try folder.install($0, info: PluginBundleReader.read($0)) },
        workFolder: root.appendingPathComponent("work"), downloads: root.appendingPathComponent("downloads"),
        base: ReleaseManifestTests.base)
    }

    func errors() -> [UpdateError?] {
      guard case .results(let results) = controller.message else { return [] }
      return results.map(\.error)
    }
  }

  @Test func aRefusedUpdateFromTheCardLeavesTheOldPlugin() async throws {
    // The real check, against a team: the fake download is not signed.
    let scene = try Scene(verifyPlugin: { PluginSignature.verify($0, teamID: PluginSignatureTests.team) })
    await scene.controller.loadRepository()
    await scene.controller.installFromRepository("a")
    #expect(scene.errors() == [.pluginSignature])
    #expect(scene.folder.installed("a")?.version == "1")
  }

  @Test func aRefusedUpdateFromTheBannerLeavesTheOldPlugin() async throws {
    let scene = try Scene(verifyPlugin: { PluginSignature.verify($0, teamID: nil) })
    await scene.controller.checkNow()
    #expect(scene.controller.offers.map(\.id).contains("a"))
    await scene.controller.install(["a"])
    #expect(scene.errors() == [.noTeamSignature])
    #expect(scene.folder.installed("a")?.version == "1")
    #expect(scene.controller.offers.map(\.id).contains("a"))
  }

  @Test func anAcceptedUpdateReplacesThePlugin() async throws {
    let scene = try Scene(verifyPlugin: { _ in nil })
    await scene.controller.loadRepository()
    await scene.controller.installFromRepository("a")
    #expect(scene.errors() == [nil])
    #expect(scene.folder.installed("a")?.version == "2")
  }
}
