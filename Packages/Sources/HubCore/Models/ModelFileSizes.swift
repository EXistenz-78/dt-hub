import Foundation

/// How much room a file of the models folder takes: the file and, for the big ones, its `-tensordata`.
public enum ModelFileSizes {
  /// Nil when the folder is not known (a server elsewhere) or the file is not in it.
  public static func bytes(of file: String, in folder: URL?) -> Int? {
    guard let folder, !file.isEmpty, !file.contains("/") else { return nil }
    func size(_ name: String) -> Int? {
      let path = folder.appendingPathComponent(name).path
      return (try? FileManager.default.attributesOfItem(atPath: path))?[.size] as? Int
    }
    return size(file).map { $0 + (size(file + "-tensordata") ?? 0) }
  }
}
