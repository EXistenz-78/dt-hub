# Lista unica dei plug-in: piano

**Spec:** `docs/superpowers/specs/2026-12-13-plugin-list-unica-design.md`

## Task 1: unione (HubCore)
- `Packages/Sources/HubCore/Updates/PluginCatalog.swift`, test in `Packages/Tests/HubCoreTests/PluginCatalogTests.swift`
- `PluginListRow { id, name, entry: PluginEntry?, catalog: PluginCatalogRow? }`
- `PluginCatalog.list(entries:repository:supportedContracts:) -> [PluginListRow]`: versioni installate dagli `entries`
  (esclusi i `broken:` e senza versione), nome dall'entry se installato, ordine `localizedStandardCompare` poi id.

## Task 2: vista
- `App/Plugins/PluginsPreferencesView.swift`: una sezione; «fatto» solo su righe installate.
- `App/Localizable.xcstrings`: `repo.title` → `prefs.plugins.list.title`, via `repo.installed`.
- README: frase su «Available in the repository».

## Punti da controllare
- Dopo la rimozione la riga non deve dire «Fatto. Attivo dopo il riavvio».
- Cartella danneggiata di un plug-in del repository: riga danneggiata più riga «Installa».
- Plug-in installato senza repository: visibile.
