import Foundation
import Testing

@testable import PromptMasterI4

@Suite("The import of the Generation prompt")
struct ImportTests {
  private let catalog = I4Catalog(database: I4Data.embeddedDatabase, config: I4Data.embeddedConfig)

  private let sample = """
    {
      "high_level_description": "A harbour at dawn.",
      "style_description": {
        "aesthetics": "quiet and vast, with a cold calm",
        "lighting": "Neon lighting, Soft light",
        "medium": "oil on linen, thick strokes",
        "art_style": "a loose seascape",
        "color_palette": ["#112233", "nonsense"]
      },
      "compositional_deconstruction": {
        "background": "a grey sea",
        "elements": [
          {"type": "obj", "bbox": [100, 50, 600, 500], "desc": "a red boat", "color_palette": ["#FF0000"]},
          {"type": "text", "bbox": [1, 1, 2, 2], "text": "OPEN", "desc": "a painted sign"}
        ]
      }
    }
    """

  private func imported(_ text: String, into document: I4Document = I4Document()) throws -> I4Document {
    document.importing(try #require(I4Import.parse(text)), catalog: catalog)
  }

  @Test func plainTextAndForeignJSONAreNotACaption() {
    for text in ["", "a harbour at dawn", "[1, 2]", "{\"layers\": []}", "{\"high_level_description\": 3}", "{ broken", "lora, {\"high_level_description\": \"x\"}"] {
      #expect(I4Import.parse(text) == nil, "\(text)")
    }
    #expect(I4Import.parse("  {\"high_level_description\": \"x\"}\n") != nil)
    #expect(I4Import.parse("{\"high_level_description\": \"" + String(repeating: "a", count: 100_001) + "\"}") == nil)
  }

  @Test func everythingGoesInItsFieldAndCardsGetTheirBoxes() throws {
    let document = try imported(sample)
    #expect(document.description == "A harbour at dawn." && document.mode == .art && document.background == "a grey sea")
    #expect(document.colors == ["#112233"])
    #expect(document.styleText["aesthetics"] == "quiet and vast, with a cold calm")
    #expect(document.styleText["style"] == "a loose seascape")
    #expect(document.styleText["medium"] == "oil on linen, thick strokes")
    // The names of two terms in the order of the categories: ticked, no free text.
    #expect(document.styleText["lighting"] == nil && document.selection == ["ls_neon", "lq_soft"])
    #expect(document.elements.map(\.id) == [1, 2] && document.nextElementID == 3)
    #expect(document.elements[0].bbox == BBox(y0: 100, x0: 50, y1: 600, x1: 500) && document.elements[0].colors == ["#FF0000"])
    #expect(document.elements[1].type == .text && document.elements[1].text == "OPEN" && document.elements[1].bbox == nil)
  }

  @Test func whatWasImportedCountsAsWrittenUntilItChanges() throws {
    var document = try imported(sample)
    #expect(document.fieldsToWrite(catalog: catalog).isEmpty)
    document.styleText["aesthetics"] = "loud"
    #expect(document.fieldsToWrite(catalog: catalog).map(\.id) == ["aesthetics"])
  }

  @Test func theCaptionOfTheTabComesBackTheSame() throws {
    var document = I4Document()
    document.description = "a harbour"
    document.background = "fog"
    for id in ["fr_closeup", "mo_peaceful", "lq_soft", "fs_portra400", "bg_white"] { document.choose(id, catalog: catalog) }
    document.addColor("#ABCDEF")
    let id = document.addElement(type: .text, bbox: BBox(y0: 0, x0: 0, y1: 500, x1: 500))
    document.updateElement(id) { $0.desc = "a sign"; $0.text = "HI" }
    let json = document.caption(catalog: catalog).json
    let back = try imported(json)
    #expect(back.caption(catalog: catalog).json == json)
    #expect(back.selection.contains("fr_closeup") && back.selection.contains("mo_peaceful"))
  }

  @Test func theImportReplacesWhatWasThereAndNeverReusesAnID() throws {
    var old = I4Document()
    old.addElement()
    old.choose("fr_wide", catalog: catalog)
    old.styleText["medium"] = "old"
    let document = try imported("{\"high_level_description\": \"new\"}", into: old)
    #expect(document.description == "new" && document.elements.isEmpty && document.selection.isEmpty && document.styleText.isEmpty)
    #expect(document.nextElementID == 2)
  }

  @Test func theTextsOfTheSectionsBehaveLikeTheBackdrop() {
    var document = I4Document()
    document.styleText = ["lighting": "dusk", "style": "shot wide"]
    document.choose("lq_soft", catalog: catalog)
    #expect(document.rawText(.lighting, catalog: catalog) == "dusk, Soft light")
    #expect(document.hasGeneralContent)
    document.setMode(.art, catalog: catalog)
    #expect(document.styleText == ["lighting": "dusk"])
    document.clearGeneral()
    #expect(document.styleText.isEmpty && !document.hasGeneralContent)
  }

  @Test func aSessionSavedBeforeTheTextsStillOpens() throws {
    var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(I4Document())) as? [String: Any])
    object["styleText"] = nil
    let document = try JSONDecoder().decode(I4Document.self, from: JSONSerialization.data(withJSONObject: object))
    #expect(document.styleText.isEmpty)
  }

  @MainActor
  @Test func theStateImportsOnlyAValidPromptAndNotWhileWriting() {
    let state = I4State(
      data: I4Data(database: I4Data.embeddedDatabase, config: I4Data.embeddedConfig, warnings: []),
      store: I4Store(storage: MemoryStorage()), italian: false)
    state.active = true
    state.update(generationPrompt: "a harbour")
    #expect(!state.canImport && !state.importFromGeneration())
    state.update(generationPrompt: sample)
    state.editJSON("by hand")
    state.isWriting = true
    #expect(!state.canImport && !state.importFromGeneration() && state.hasEditedJSON)
    state.isWriting = false
    #expect(state.canImport && state.importFromGeneration())
    #expect(!state.hasEditedJSON && state.document.elements.count == 2 && state.expandedElements.isEmpty)
    #expect(!state.status.isEmpty)
  }
}

@MainActor
@Suite("The import tool")
struct ImportToolTests {
  @Test func importJSONReadsTheArgumentOrThePromptAndRefusesTheRest() async {
    let tools = ToolsTests()
    #expect(await tools.call("import_json").isError)
    #expect(await tools.call("import_json", ["json": "a harbour"]).isError)
    #expect(!(await tools.call("import_json", ["json": "{\"high_level_description\": \"x\"}"])).isError)
    #expect(tools.state.document.description == "x")
    tools.state.update(generationPrompt: "{\"high_level_description\": \"y\"}")
    #expect(!(await tools.call("import_json")).isError && tools.state.document.description == "y")
    #expect(!(await tools.call("set_brief", ["lighting": "dusk"])).isError && tools.state.document.styleText == ["lighting": "dusk"])
  }
}
