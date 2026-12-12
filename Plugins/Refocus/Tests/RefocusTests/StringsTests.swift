import Testing

@testable import Refocus

@Suite("Strings")
struct StringsTests {
  @Test func everyWordIsInBothLanguages() {
    for key in L.Key.allCases {
      #expect(L.isDefined(key, italian: true), "\(key) has no Italian")
      #expect(L.isDefined(key, italian: false), "\(key) has no English")
    }
  }

  @Test func downloadingShowsThePercentage() {
    for italian in [false, true] { #expect(L.format(.downloading, 42, italian: italian).contains("42")) }
  }

  /// The model is about 670 MB: the button must not promise less.
  @Test func theDownloadButtonSaysTheRealSize() {
    for italian in [false, true] { #expect(L.text(.downloadModel, italian: italian).contains("670 MB")) }
  }
}
