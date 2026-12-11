import Testing

@testable import HubKit

@Suite("Ideogram caption layout")
struct IdeogramCaptionTextTests {
  let compact =
    ##"{"high_level_description":"a {b}, [c]: \"d\"","compositional_deconstruction":{"background":"città","elements":[{"type":"obj","desc":"x","bbox":[1,2,3,4]},{"type":"obj","desc":"y","color_palette":["#fff","#000"]}]},"extra":{}}"##
  let indented = """
    {
      "high_level_description": "a {b}, [c]: \\"d\\"",
      "compositional_deconstruction": {
        "background": "città",
        "elements": [
          {
            "type": "obj",
            "desc": "x",
            "bbox": [1, 2, 3, 4]
          },
          {
            "type": "obj",
            "desc": "y",
            "color_palette": ["#fff", "#000"]
          }
        ]
      },
      "extra": {}
    }
    """

  @Test func theCaptionIsLaidOutAndPackedBackExactly() {
    #expect(IdeogramCaptionText.indented(compact) == indented)
    #expect(IdeogramCaptionText.compact(indented) == compact)
  }

  /// Whatever the person edits by hand: the model still gets one line, with their keys and their order.
  @Test func theModelGetsTheCaptionOnOneLine() {
    var parameters = GenerationParameters()
    #expect(GenerationJob(prompt: "  \n" + indented + "\n", model: "m", parameters: parameters).promptWithTriggers == compact)
    parameters.loras = [LoRASelection(file: "l", trigger: "trig")]
    #expect(GenerationJob(prompt: indented, model: "m", parameters: parameters).promptWithTriggers == "trig " + compact)
  }

  @Test(arguments: [
    "a cat\non a mat", "{\n  \"prompt\": \"another JSON\"\n}",
    "{\n  \"compositional_deconstruction\": {\n  broken", "see {compositional_deconstruction}\nbelow",
  ])
  func anyOtherPromptIsSentAsWritten(_ prompt: String) {
    #expect(GenerationJob(prompt: prompt, model: "m", parameters: .init()).promptWithTriggers == prompt)
  }
}
