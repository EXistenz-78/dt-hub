import Foundation
import Security

/// The check a plug-in downloaded from the repository must pass before it is installed: a valid signature (strict, nested
/// code included) made by the same developer team as the running app. The team is read from the app's own signature at
/// run time; an app without one (an ad-hoc or unsigned build) accepts no downloaded plug-in.
public enum PluginSignature {
  /// The code requirement a plug-in must meet for this team.
  public static func requirement(teamID: String) -> String {
    "anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\""
  }

  /// A team identifier as Apple issues them: ten letters and digits. Anything else is not put in a requirement.
  static func isTeamID(_ text: String) -> Bool {
    text.count == 10 && text.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
  }

  /// The team that signed the running app, or nil when it has none (ad hoc, unsigned, a test runner).
  public static let runningTeamID: String? = {
    var code: SecCode?
    guard SecCodeCopySelf([], &code) == errSecSuccess, let code else { return nil }
    var staticCode: SecStaticCode?
    guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return nil }
    return teamID(of: staticCode)
  }()

  static func teamID(of code: SecStaticCode) -> String? {
    var info: CFDictionary?
    guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
      let dictionary = info as? [String: Any],
      let team = dictionary[kSecCodeInfoTeamIdentifier as String] as? String, isTeamID(team)
    else { return nil }
    return team
  }

  /// Checks the bundle against the team: nil when it may be installed, otherwise why not.
  public static func verify(_ bundle: URL, teamID: String?) -> UpdateError? {
    guard let teamID, isTeamID(teamID) else { return .noTeamSignature }
    var code: SecStaticCode?
    guard SecStaticCodeCreateWithPath(bundle as CFURL, [], &code) == errSecSuccess, let code else {
      return .pluginSignature
    }
    var requirement: SecRequirement?
    guard SecRequirementCreateWithString(Self.requirement(teamID: teamID) as CFString, [], &requirement) == errSecSuccess,
      let requirement
    else { return .pluginSignature }
    let flags = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
    guard SecStaticCodeCheckValidityWithErrors(code, flags, requirement, nil) == errSecSuccess else {
      return .pluginSignature
    }
    return nil
  }

  /// The real check, against the team of the running app; it runs away from the main thread.
  public static let live: @Sendable (URL) async -> UpdateError? = { bundle in
    await Task.detached(priority: .utility) { verify(bundle, teamID: runningTeamID) }.value
  }
}
