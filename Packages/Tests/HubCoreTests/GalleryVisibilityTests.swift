import Foundation
import HubKit
import Testing

@testable import HubCore

/// Showing and hiding the sources of the Explore gallery: the projects and the extra folders.
@MainActor
struct GalleryVisibilityTests {
  private struct Env {
    let root: URL
    var output: URL { root.appendingPathComponent("out", isDirectory: true) }
    var folders: GalleryFoldersStore { GalleryFoldersStore(fileURL: root.appendingPathComponent("folders.json")) }
    var favorites: FavoritesStore { FavoritesStore(fileURL: root.appendingPathComponent("fav.json")) }
    var index: GalleryIndex { GalleryIndex(cacheURL: root.appendingPathComponent("index.json")) }
    @MainActor func model(output other: URL? = nil) -> GalleryModel {
      GalleryModel(outputFolder: other ?? output, folders: folders, favorites: favorites, index: index)
    }
  }

  private func makeEnv() -> Env {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("gvis-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return Env(root: root)
  }

  /// Saves one picture whose prompt is `name`, so that a test can name what is shown.
  private func save(_ name: String, in folder: URL) throws {
    let job = GenerationJob(prompt: name, model: "m.ckpt", parameters: GenerationParameters(seed: 1, randomSeed: false))
    _ = try PNGImageStore(folder: folder).save(
      testImage(), job: job, index: 0, date: Date(timeIntervalSince1970: 1_790_000_000))
  }

  private func extra(_ env: Env, _ path: String) throws -> URL {
    let folder = env.root.appendingPathComponent(path, isDirectory: true)
    try save(folder.lastPathComponent, in: folder)
    return folder
  }

  private func project(_ env: Env) throws {
    try FileManager.default.createDirectory(at: env.output, withIntermediateDirectories: true)
    let made = try ProjectCatalog(outputFolder: env.output).create(named: "Uno")
    try save("progetto", in: made.folder)
  }

  /// The names of the pictures shown.
  private func shown(_ model: GalleryModel) -> Set<String> {
    let names = ["progetto", "foto 2", "foto", "inner", "root"]
    return Set(
      model.visible.map { entry in
        names.first { entry.searchText.contains("\"prompt\":\"\($0)\"") } ?? entry.path
      })
  }

  @Test func hidingAFolderTakesItsPicturesOutAndShowingItBringsThemBack() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    try project(env)
    let (foto, other) = (try extra(env, "Foto"), try extra(env, "Foto 2"))
    let model = env.model()
    await model.addFolder(foto)
    await model.addFolder(other)
    #expect(model.sources == [.projects, .folder(foto), .folder(other)])
    #expect(shown(model) == ["progetto", "foto", "foto 2"] && !model.hidesSomething)
    model.toggle(.folder(foto))
    #expect(shown(model) == ["progetto", "foto 2"], "a name that starts the same is another folder")
    #expect(!model.isVisible(.folder(foto)) && model.hidesSomething)
    model.toggle(.folder(foto))
    #expect(shown(model) == ["progetto", "foto", "foto 2"] && !model.hidesSomething)
  }

  @Test func hidingProjectsLeavesTheFolders() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    try project(env)
    let model = env.model()
    await model.addFolder(try extra(env, "Foto"))
    model.toggle(.projects)
    #expect(shown(model) == ["foto"])
  }

  @Test func optionClickShowsOnlyThatSourceThenInvertsIt() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    try project(env)
    let (foto, other) = (try extra(env, "Foto"), try extra(env, "Foto 2"))
    let model = env.model()
    await model.addFolder(foto)
    await model.addFolder(other)
    model.solo(.folder(foto))
    #expect(shown(model) == ["foto"])
    model.solo(.folder(foto))
    #expect(shown(model) == ["progetto", "foto 2"])
    model.solo(.folder(foto))
    #expect(shown(model) == ["foto"])
  }

  @Test func theDeepestFolderOwnsAPictureAndProjectsOwnTheOutputFolder() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    try project(env)
    // `root` holds the output folder and `inner`.
    try save("root", in: env.root.appendingPathComponent("loose", isDirectory: true))
    let inner = try extra(env, "inner")
    let model = env.model()
    await model.addFolder(env.root)
    await model.addFolder(inner)
    #expect(shown(model) == ["progetto", "root", "inner"])
    model.toggle(.folder(env.root))
    #expect(shown(model) == ["progetto", "inner"])
  }

  /// A folder reached through a link (as `/tmp` is) still owns the pictures the scan finds in it.
  @Test func aFolderReachedThroughALinkOwnsItsPictures() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    _ = try extra(env, "real/Foto")
    let link = env.root.appendingPathComponent("link", isDirectory: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: env.root.appendingPathComponent("real"))
    let folder = link.appendingPathComponent("Foto", isDirectory: true)
    let model = env.model()
    await model.addFolder(folder)
    #expect(shown(model) == ["foto"])
    model.toggle(.folder(folder))
    #expect(shown(model).isEmpty)

    let tmp = URL(fileURLWithPath: "/tmp/gvis-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: tmp) }
    try save("inner", in: tmp)
    await model.addFolder(tmp)
    #expect(shown(model) == ["inner"])
    model.toggle(.folder(tmp))
    #expect(shown(model).isEmpty)
  }

  @Test func aHiddenPictureLeavesTheSelection() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    let folder = try extra(env, "Foto")
    let model = env.model()
    await model.addFolder(folder)
    model.selection = ResultSelection(only: try #require(model.visible.first).path)
    model.toggle(.folder(folder))
    #expect(model.selection.ids.isEmpty)
  }

  @Test func theChoiceSurvivesAModelMadeAgain() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    try project(env)
    let folder = try extra(env, "Foto")
    let model = env.model()
    await model.addFolder(folder)
    model.toggle(.projects)
    let again = env.model()
    let kept = try #require(again.extraFolders.first)
    #expect(!again.isVisible(.projects) && again.isVisible(.folder(kept)))
    #expect(shown(again) == ["foto"])
    again.toggle(.folder(kept))
    #expect(shown(env.model()).isEmpty)
  }

  @Test func aRemovedFolderIsForgotten() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    let folder = try extra(env, "Foto")
    let model = env.model()
    await model.addFolder(folder)
    model.toggle(.folder(folder))
    await model.removeFolder(folder)
    #expect(!model.hidesSomething)
    #expect(env.folders.loadHidden().isEmpty)
    await model.addFolder(folder)
    #expect(shown(model) == ["foto"] && !model.hidesSomething)
  }

  /// The scan after a removal takes time: the pictures of the folder leave at once, they do not come back into sight.
  @Test func removingAFolderTakesItsPicturesOutBeforeTheScanEnds() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    let outer = env.root.appendingPathComponent("outer", isDirectory: true)
    let nested = outer.appendingPathComponent("nested", isDirectory: true)
    let gone = env.root.appendingPathComponent("gone", isDirectory: true)
    let entries = [outer.appendingPathComponent("a.png"), nested.appendingPathComponent("b.png"), gone.appendingPathComponent("c.png")]
      .map { GalleryEntry(path: $0.standardizedFileURL.path, date: .now, project: "P", searchText: "") }
    env.folders.save([outer, nested, gone])
    let gate = DispatchSemaphore(value: 0)
    let model = GalleryModel(
      outputFolder: env.output, folders: env.folders, favorites: env.favorites, index: env.index,
      scan: { _, extras in
        if extras.count < 3 { gate.wait() }
        return entries
      })
    await model.refresh()
    model.toggle(.folder(try #require(model.extraFolders.last)))
    #expect(model.visible.count == 2)
    let removal = Task { await model.removeFolder(try #require(model.extraFolders.last)) }
    while !model.isIndexing { await Task.yield() }
    #expect(model.visible.map(\.path) == entries.prefix(2).map(\.path), "the hidden pictures do not show while scanning")
    gate.signal()
    gate.signal()
    _ = try await removal.value

    // A folder inside another one: its pictures stay, the outer folder owns them now.
    let second = Task { await model.removeFolder(try #require(model.extraFolders.last)) }
    while !model.isIndexing { await Task.yield() }
    #expect(model.entries.contains { $0.path == entries[1].path })
    gate.signal()
    _ = try await second.value
  }

  @Test func aHiddenEntryForAnUnknownFolderDoesNothing() async throws {
    let env = makeEnv()
    defer { try? FileManager.default.removeItem(at: env.root) }
    let folder = try extra(env, "Foto")
    env.folders.saveHidden([folder.path])
    let model = env.model()
    #expect(!model.hidesSomething)
    await model.addFolder(folder)
    #expect(shown(model) == ["foto"] && !model.hidesSomething, "a folder just added is shown")
  }
}
