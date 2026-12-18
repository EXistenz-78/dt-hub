import Foundation

/// The words of the plug-in, in Italian and English. A plug-in bundle holds only its library, so there are no
/// `.strings` files: the table is here (the tests check both languages are complete).
enum L {
  enum Key: CaseIterable {
    // The list
    case title, description, descriptionPlaceholder, photo, art, shuffle, aesthetics, lighting, photoStyle, artStyle, medium
    case none, palette, addColor, removeColor, background, backgroundPlaceholder
    // The elements
    case elements, addObject, addText, objectPlaceholder, textPlaceholder, lettering, printedText
    case printedTextPlaceholder, position, noPosition, positionPlaceholder, positionInvalid, moveUp, moveDown, removeElement
    case noDescription, emptyText
    // The canvas
    case canvas, generation, canvasHint, placeHint
    // The JSON
    case reviewJSON, jsonEdited, restore, copy, close, send, sending
    // The language model
    case writeWithLLM, writing, llmTable, stateRaw, stateWritten, stateStale, stateEmpty, writtenCount, writingField
    case clearGeneral, clearElements
    case failedFields, llmFailed, handEditedDropped, handEditedKept, nothingToWrite
    // What happened
    case importFromGeneration, importHelp, importConfirm, importReplace, cancel, imported, importedText
    case sent, sentWithConflicts, notAnswered, missingCategory
    case unreadableFile, unknownSchema, repeatedIDs
  }

  static var systemIsItalian: Bool {
    Locale.preferredLanguages.first?.hasPrefix("it") ?? false
  }

  static func text(_ key: Key, italian: Bool = systemIsItalian) -> String {
    (italian ? it : en)[key] ?? en[key] ?? "\(key)"
  }

  static func isDefined(_ key: Key, italian: Bool) -> Bool { (italian ? it : en)[key] != nil }

  static func format(_ key: Key, _ args: CVarArg..., italian: Bool = systemIsItalian) -> String {
    String(format: text(key, italian: italian), arguments: args)
  }

  private static let en: [Key: String] = [
    .title: "General", .description: "High level description",
    .descriptionPlaceholder: "The whole picture: who or what, doing what, where", .photo: "Photo", .art: "Art",
    .shuffle: "Shuffle", .aesthetics: "Aesthetics", .lighting: "Lighting", .photoStyle: "Photo", .artStyle: "Art style",
    .medium: "Medium", .none: "—", .palette: "Color palette", .addColor: "Add a color", .removeColor: "Remove this color",
    .background: "Background", .backgroundPlaceholder: "What is behind everything else",
    .elements: "Elements", .addObject: "Add an object", .addText: "Add a text",
    .objectPlaceholder: "Describe the object", .textPlaceholder: "How the lettering looks, not what it says",
    .lettering: "Text & Lettering", .printedText: "Text (rendered as written)", .printedTextPlaceholder: "The words in the picture",
    .position: "Position", .noPosition: "no position", .positionPlaceholder: "y0, x0, y1, x1 (0–1000, sides of at least 20)",
    .positionInvalid: "Not a position: four numbers from 0 to 1000, each side at least 20 long.",
    .moveUp: "Move up", .moveDown: "Move down", .removeElement: "Remove this element",
    .noDescription: "(no description)", .emptyText: "(no text)",
    .canvas: "Canvas", .generation: "Generation", .placeHint: "Draw a box to give E%d its position.",
    .canvasHint: "Drag on the empty canvas to make an object. Click the tag of a selected box to switch object ↔ text.",
    .writeWithLLM: "Write with LLM", .writing: "Writing…", .llmTable: "What the LLM gets", .stateRaw: "raw",
    .stateWritten: "written", .stateStale: "to rewrite", .stateEmpty: "empty",
    .writtenCount: "%d sentence(s) written.", .writingField: "Writing… field %d of %d",
    .clearGeneral: "Clear the General card", .clearElements: "Remove every element",
    .failedFields: "No sentence for: %@ (the raw text stays).", .llmFailed: "%@",
    .handEditedDropped: "The JSON you edited by hand was replaced.", .handEditedKept: "The JSON you edited while it wrote was kept.", .nothingToWrite: "Every field with something in it already has its sentence.",
    .reviewJSON: "Review JSON", .jsonEdited: "JSON edited by hand", .restore: "Restore from the fields", .copy: "Copy",
    .close: "Close", .send: "Send", .sending: "Sending…",
    .importFromGeneration: "Import", .importHelp: "Import the JSON caption of the Generation prompt",
    .importConfirm: "Replace what is in the tab with the Generation prompt?", .importReplace: "Replace", .cancel: "Cancel",
    .imported: "Imported from Generation. Elements: %d.", .importedText: "Free text",
    .sent: "Caption sent to Generation.", .sentWithConflicts: "Caption sent. %d conflict(s) waiting in the app.",
    .notAnswered: "No answer from the app.",
    .missingCategory: "The category “%@” is not in the database: that list is shorter.",
    .unreadableFile: "%@ cannot be read: using the copy built into the plug-in.",
    .unknownSchema: "%@ has a layout this plug-in does not know: using the copy built into the plug-in.",
    .repeatedIDs: "%@ uses the same id twice: using the copy built into the plug-in.",
  ]

  private static let it: [Key: String] = [
    .title: "Generale", .description: "High level description",
    .descriptionPlaceholder: "L'immagine intera: chi o che cosa, che cosa fa, dove", .photo: "Foto", .art: "Arte",
    .shuffle: "Shuffle", .aesthetics: "Aesthetics", .lighting: "Lighting", .photoStyle: "Photo", .artStyle: "Art style",
    .medium: "Medium", .none: "—", .palette: "Palette colori", .addColor: "Aggiungi un colore", .removeColor: "Togli questo colore",
    .background: "Background", .backgroundPlaceholder: "Che cosa c'è dietro a tutto il resto",
    .elements: "Elementi", .addObject: "Aggiungi oggetto", .addText: "Aggiungi testo",
    .objectPlaceholder: "Descrivi l'oggetto", .textPlaceholder: "Com'è la scritta, non che cosa dice",
    .lettering: "Text & Lettering", .printedText: "Testo (reso verbatim)", .printedTextPlaceholder: "Le parole che compaiono nell'immagine",
    .position: "Posizione", .noPosition: "nessuna posizione", .positionPlaceholder: "y0, x0, y1, x1 (0–1000, lati di almeno 20)",
    .positionInvalid: "Non è una posizione: servono quattro numeri da 0 a 1000, con lati lunghi almeno 20.",
    .moveUp: "Sposta su", .moveDown: "Sposta giù", .removeElement: "Togli questo elemento",
    .noDescription: "(nessuna descrizione)", .emptyText: "(testo vuoto)",
    .canvas: "Canvas", .generation: "Generazione", .placeHint: "Disegna un riquadro per dare la posizione a E%d.",
    .canvasHint: "Trascina sul vuoto per fare un oggetto. Clic sull'etichetta di un riquadro selezionato: oggetto ↔ testo.",
    .writeWithLLM: "Scrivi con LLM", .writing: "Sto scrivendo…", .llmTable: "Cosa riceve l'LLM", .stateRaw: "grezzo",
    .stateWritten: "riscritto", .stateStale: "da riscrivere", .stateEmpty: "vuoto",
    .writtenCount: "%d frasi scritte.", .writingField: "Sto scrivendo… campo %d di %d",
    .clearGeneral: "Svuota la card Generale", .clearElements: "Togli tutti gli elementi",
    .failedFields: "Nessuna frase per: %@ (resta il testo grezzo).", .llmFailed: "%@",
    .handEditedDropped: "Il JSON modificato a mano è stato sostituito.", .handEditedKept: "Il JSON modificato mentre scriveva è rimasto.", .nothingToWrite: "Ogni campo con qualcosa dentro ha già la sua frase.",
    .reviewJSON: "Rivedi JSON", .jsonEdited: "JSON modificato a mano", .restore: "Ripristina dai campi", .copy: "Copia",
    .close: "Chiudi", .send: "Invia", .sending: "Invio…",
    .importFromGeneration: "Importa", .importHelp: "Importa la didascalia JSON dal prompt della Generazione",
    .importConfirm: "Sostituire il contenuto della scheda con il prompt della Generazione?", .importReplace: "Sostituisci",
    .cancel: "Annulla", .imported: "Importato dalla Generazione. Elementi: %d.", .importedText: "Testo libero",
    .sent: "Didascalia inviata alla Generazione.", .sentWithConflicts: "Didascalia inviata. %d conflitti in attesa nell'app.",
    .notAnswered: "Nessuna risposta dall'app.",
    .missingCategory: "La categoria «%@» non è nel database: quell'elenco è più corto.",
    .unreadableFile: "%@ non si legge: uso la copia incorporata nel plug-in.",
    .unknownSchema: "%@ ha un formato che questo plug-in non conosce: uso la copia incorporata.",
    .repeatedIDs: "%@ usa lo stesso id due volte: uso la copia incorporata nel plug-in.",
  ]
}
