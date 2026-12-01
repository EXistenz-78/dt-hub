import Foundation
import Observation

/// Where a picture of the Explore gallery comes from: the output folder (the projects) or a folder added by hand.
public enum GallerySource: Hashable, Sendable {
  case projects
  case folder(URL)

  /// How the source is written in the file of the hidden ones.
  var key: String {
    switch self {
    case .projects: ""
    case .folder(let url): url.path
    }
  }
}

/// The state of the Explore gallery: the pictures found, the extra folders, the stars, the search and the selection.
/// The scan runs off the main actor; the file of the last scan shows at once.
@MainActor @Observable
public final class GalleryModel {
  public private(set) var entries: [GalleryEntry]
  public private(set) var isIndexing = false
  public private(set) var extraFolders: [URL]
  public private(set) var favorites: Set<String>
  public var query = ""
  public var onlyFavorites = false
  /// The keys of the sources hidden; one of a folder no longer in the list hides nothing.
  private var hidden: Set<String>
  /// The selection, by file path.
  public var selection = ResultSelection<String>()

  /// Where the projects are.
  @ObservationIgnored public private(set) var outputFolder: URL
  @ObservationIgnored private let foldersStore: GalleryFoldersStore
  @ObservationIgnored private let favoritesStore: FavoritesStore
  @ObservationIgnored private let index: GalleryIndex
  /// How the folders are scanned (the index's `refresh`; a test puts its own).
  @ObservationIgnored private let scan: @Sendable (URL, [URL]) -> [GalleryEntry]
  /// Which scan is the latest one: an older scan that ends later is dropped.
  @ObservationIgnored private var latestScan = UUID()
  /// The pictures taken out while a scan was running: that scan may still have seen them.
  @ObservationIgnored private var removedDuringScan: Set<String> = []

  public init(
    outputFolder: URL, folders: GalleryFoldersStore, favorites: FavoritesStore, index: GalleryIndex,
    scan: (@Sendable (URL, [URL]) -> [GalleryEntry])? = nil
  ) {
    self.scan = scan ?? { index.refresh(outputFolder: $0, extraFolders: $1) }
    self.outputFolder = outputFolder
    foldersStore = folders
    favoritesStore = favorites
    self.index = index
    entries = index.cached()
    extraFolders = folders.load()
    self.favorites = favorites.load()
    hidden = folders.loadHidden()
  }

  /// The pictures of the shown sources that match the search and the star filter, newest first.
  public var visible: [GalleryEntry] {
    GalleryFilter.apply(shownEntries, query: query, onlyFavorites: onlyFavorites, favorites: favorites)
  }

  // MARK: Sources

  /// The projects, then the extra folders in the order of the list.
  public var sources: [GallerySource] { [.projects] + extraFolders.map(GallerySource.folder) }

  public func isVisible(_ source: GallerySource) -> Bool { !hidden.contains(source.key) }

  public var hidesSomething: Bool { !sources.allSatisfy(isVisible) }

  /// Shows a hidden source, hides a shown one.
  public func toggle(_ source: GallerySource) {
    hide(hidden.symmetricDifference([source.key]))
  }

  /// Shows only `source`; when it is already the only one shown, hides it and shows all the others.
  public func solo(_ source: GallerySource) {
    let isAlone = sources.filter(isVisible) == [source]
    hide(Set(sources.filter { ($0 == source) == isAlone }.map(\.key)))
  }

  private func hide(_ keys: Set<String>) {
    hidden = keys
    foldersStore.saveHidden(keys)
    clampSelection()
  }

  /// The pictures of the sources that are shown. A picture under the output folder belongs to the projects; any other
  /// one to the deepest extra folder that holds it.
  private var shownEntries: [GalleryEntry] {
    guard hidesSomething else { return entries }
    let projects = Self.prefixes(outputFolder)
    let folders = extraFolders
      .flatMap { folder in Self.prefixes(folder).map { (prefix: $0, shown: isVisible(.folder(folder))) } }
      .sorted { $0.prefix.count > $1.prefix.count }
    let showsProjects = isVisible(.projects)
    return entries.filter { entry in
      if projects.contains(where: entry.path.hasPrefix) { return showsProjects }
      return folders.first { entry.path.hasPrefix($0.prefix) }?.shown ?? true
    }
  }

  /// The starts of the paths under a folder, both as written and with its links followed: the scan may report either.
  private static func prefixes(_ folder: URL) -> Set<String> {
    [folder.standardizedFileURL.path + "/", folder.resolvingSymlinksInPath().path + "/"]
  }

  public func setOutputFolder(_ url: URL) { outputFolder = url }

  /// Scans again; the pictures found replace `entries` at the end.
  public func refresh() async {
    let mine = UUID()
    latestScan = mine
    removedDuringScan = []
    isIndexing = true
    let (output, extras, scan) = (outputFolder, extraFolders, scan)
    let found = await Task.detached { scan(output, extras) }.value
    // A newer scan has started since: its result is the one that counts.
    guard latestScan == mine else { return }
    entries = found.filter { !removedDuringScan.contains($0.path) }
    isIndexing = false
    clampSelection()
  }

  public func addFolder(_ url: URL) async {
    guard !extraFolders.contains(url) else { return }
    extraFolders.append(url)
    foldersStore.save(extraFolders)
    // A folder just added is shown.
    forgetHidden(url)
    await refresh()
  }

  public func removeFolder(_ url: URL) async {
    extraFolders.removeAll { $0 == url }
    foldersStore.save(extraFolders)
    forgetHidden(url)
    // Its pictures leave at once: while the scan runs they would belong to no source, and show even if hidden.
    let kept = ([outputFolder] + extraFolders).flatMap(Self.prefixes)
    let gone = Self.prefixes(url)
    entries.removeAll { entry in
      gone.contains(where: entry.path.hasPrefix) && !kept.contains(where: entry.path.hasPrefix)
    }
    clampSelection()
    await refresh()
  }

  private func forgetHidden(_ folder: URL) {
    if hidden.remove(GallerySource.folder(folder).key) != nil { foldersStore.saveHidden(hidden) }
  }

  public func toggleFavorite(_ path: String) {
    if favorites.contains(path) { favorites.remove(path) } else { favorites.insert(path) }
    favoritesStore.save(favorites)
    // With the star filter on, a picture that loses its star leaves the grid, and the selection with it.
    if onlyFavorites { clampSelection() }
  }

  /// Takes pictures that were moved to the Trash out of the gallery, the stars and the selection.
  public func removeEntries(_ paths: Set<String>) {
    entries.removeAll { paths.contains($0.path) }
    removedDuringScan.formUnion(paths)
    if !favorites.isDisjoint(with: paths) {
      favorites.subtract(paths)
      favoritesStore.save(favorites)
    }
    clampSelection()
  }

  /// Keeps in the selection only what is shown; with nothing shown that is selected, nothing is selected.
  public func clampSelection() {
    let order = visible.map(\.path)
    if selection.ids.contains(where: order.contains) {
      selection.keepOnly(order: order)
    } else {
      selection = ResultSelection<String>()
    }
  }
}
