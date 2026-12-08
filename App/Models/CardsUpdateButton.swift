import DTBridge
import DTHubDesign
import HubKit
import SwiftUI

/// The Update of a card of the Models tab: adds the new models or LoRAs of the folder and says what it did.
struct CardsUpdateButton: View {
  let kind: DTHCardKind
  let connection: DrawThingsConnection
  var finished: () -> Void = {}

  @State private var isWorking = false
  @State private var report: String?

  var body: some View {
    DSIconButton(
      String(localized: "models.update"), systemImage: "arrow.trianglehead.2.clockwise.rotate.90.circle.fill",
      tint: DS.accent,
      help: kind == .models ? String(localized: "models.update.help") : String(localized: "loras.update.help")
    ) {
      isWorking = true
      Task {
        do {
          report = summary(try await connection.updateCards(kind))
        } catch {
          report = message(error)
        }
        isWorking = false
        finished()
      }
    }
    .disabled(isWorking)
    .alert("models.update.title", isPresented: Binding(get: { report != nil }, set: { if !$0 { report = nil } })) {
    } message: {
      Text(verbatim: report ?? "")
    }
  }

  private func summary(_ outcome: DTHUpdate.Outcome) -> String {
    var lines = [
      outcome.added == 0
        ? String(localized: "models.update.none")
        : String(format: String(localized: "models.update.added"), outcome.added)
    ]
    if !outcome.unreadable.isEmpty {
      lines.append(String(localized: "models.update.unreadable") + "\n" + outcome.unreadable.map(\.path).joined(separator: "\n"))
    }
    return lines.joined(separator: "\n\n")
  }

  private func message(_ error: any Error) -> String {
    switch error {
    case DTHCardsError.unreadable(let url): String(format: String(localized: "models.update.broken"), url.path)
    case is BackendError: String(localized: "models.update.noServer")
    default: error.localizedDescription
    }
  }
}
