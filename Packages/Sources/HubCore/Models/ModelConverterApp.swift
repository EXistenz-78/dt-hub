import Foundation

/// Model Converter, the companion app that turns downloaded weights into Draw Things models.
public enum ModelConverterApp {
  /// Where to get it when it is not installed.
  public static let downloadPage = URL(string: "https://github.com/EXistenz-78/Model-Converter/releases/latest")!

  public static var applicationFolders: [URL] {
    FileManager.default.urls(for: .applicationDirectory, in: [.localDomainMask, .userDomainMask])
  }

  public static func installed(in folders: [URL] = applicationFolders) -> URL? {
    folders.lazy
      .map { $0.appending(path: "Model Converter.app", directoryHint: .isDirectory) }
      .first { FileManager.default.fileExists(atPath: $0.path) }
  }
}
