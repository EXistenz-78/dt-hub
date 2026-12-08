import Foundation

/// A piece of text kept to be dragged into the app's text fields.
public struct Snippet: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var text: String
  /// nil: not in a group.
  public var groupID: UUID?

  public init(id: UUID = UUID(), name: String, text: String, groupID: UUID? = nil) {
    self.id = id
    self.name = name
    self.text = text
    self.groupID = groupID
  }

  private enum CodingKeys: String, CodingKey { case id, name, text, groupID }

  /// Name and text are what a snippet is; the rest has a default.
  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    name = try container.decode(String.self, forKey: .name)
    text = try container.decode(String.self, forKey: .text)
    groupID = try? container.decodeIfPresent(UUID.self, forKey: .groupID)
  }
}

/// A group of snippets, which can be closed in the list.
public struct SnippetGroup: Codable, Equatable, Identifiable, Sendable {
  public var id: UUID
  public var name: String
  public var isCollapsed: Bool

  public init(id: UUID = UUID(), name: String, isCollapsed: Bool = false) {
    self.id = id
    self.name = name
    self.isCollapsed = isCollapsed
  }

  private enum CodingKeys: String, CodingKey { case id, name, isCollapsed }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
    name = try container.decode(String.self, forKey: .name)
    isCollapsed = (try? container.decodeIfPresent(Bool.self, forKey: .isCollapsed)) ?? false
  }
}
