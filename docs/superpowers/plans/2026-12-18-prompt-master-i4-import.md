# Prompt Master I4 import: Implementation Plan

**Goal:** import the Ideogram 4 JSON of the Generation prompt into the tab.
**Spec:** docs/superpowers/specs/2026-12-18-prompt-master-i4-import-design.md
**Global:** plug-in only, version 1.6; TDD; no commit without the user's go-ahead. Execution: native, in session.

1. `I4Document.styleText: [String: String]` (key `I4Field.rawValue`, decodeIfPresent) used by `rawText`, `fields`, `clearGeneral`,
   `hasGeneralContent`, `setMode`. Test: `ImportTests`, `DocumentTests`.
2. `I4Import.parse(String) -> Parsed?` and `I4Document.importing(Parsed, catalog:) -> I4Document` in `I4Import.swift`.
   Tests: round trip (caption -> import -> same JSON), plain text and foreign JSON -> nil, bad bbox/colors, term matching.
3. `I4State.update(generationPrompt:)`, `canImport`, `importJSON(_:)`; plug-in reads `context.prompt`; button with
   confirmation; four text fields; strings it/en; tool `import_json`. Tests: `ImportTests`, `ToolsTests`.
4. Docs: plug-in README, root README «Plug-in tools», Plugins/README, MCP spec; version 1.6 in the manifest.
5. `swift test` in the plug-in, bundle test in `RealPluginToolsTests`, visual check in the app.

**Review focus:** prompt with code fences or LoRA prefix (ignored); session saved by 1.5 (loads); import while the LLM writes (refused);
huge prompt (capped at 100 000 characters); element ids never reused.
