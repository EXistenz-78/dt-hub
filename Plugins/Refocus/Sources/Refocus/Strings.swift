import Foundation

/// The words of the plug-in, in Italian and English. A plug-in bundle holds only its library, so there are no
/// `.strings` files: the table is here.
enum L {
  enum Key: CaseIterable {
    case title, dropHere, choose, unreadableImage, noPicture, modelMissing, modelDamaged, downloadModel, downloading
    case downloadFailed, working
    case saveToResults, saveToDesktop, addedToResults, savedDesktop, saveFailed, notAnswered, noFolder, resultDescription
    case depthModel, downloadMoGe, mogeLicence
    case resultNotAdded, renderFailed, picture
    case depthMapMode, refocusMode, depthCurveHint, blurCurveHint, resetCurve, curve
    case lens, maxBlur, diaphragm, round, blades, rotation, catEye, highlights, highlightsHint
  }

  static var systemIsItalian: Bool {
    Locale.preferredLanguages.first?.hasPrefix("it") ?? false
  }

  static func text(_ key: Key, italian: Bool = systemIsItalian) -> String {
    (italian ? it : en)[key] ?? en[key] ?? "\(key)"
  }

  /// Whether the word is in the table of that language (the tests check both are complete).
  static func isDefined(_ key: Key, italian: Bool) -> Bool {
    (italian ? it : en)[key] != nil
  }

  static func format(_ key: Key, _ args: CVarArg..., italian: Bool = systemIsItalian) -> String {
    String(format: text(key, italian: italian), arguments: args)
  }

  private static let en: [Key: String] = [
    .title: "Refocus", .dropHere: "Drop a picture here", .choose: "Choose…",
    .unreadableImage: "This picture could not be read.", .noPicture: "That was not a picture.",
    .modelMissing: "The depth model is not on this Mac yet: download it first.",
    .modelDamaged: "The depth model is damaged: download it again.", .downloadModel: "Download the depth model (670 MB)",
    .downloading: "Downloading… %d%%", .downloadFailed: "The download failed: %@", .working: "Working…",
    .saveToResults: "Save to Results", .saveToDesktop: "Save to Desktop", .addedToResults: "Added to the Results.",
    .savedDesktop: "Saved on the Desktop as %@.", .saveFailed: "The picture could not be saved: %@",
    .notAnswered: "No answer from the app.", .noFolder: "No picture folder yet: switch the plug-in on first.",
    .resultDescription: "Refocus: focus at %d%% across and %d%% down.",
    .resultNotAdded: "The picture could not be added to the Results: %@",
    .depthModel: "Depth model", .downloadMoGe: "Download MoGe-3 (660 MB)",
    .mogeLicence: "MoGe-3: its weights are CC BY-NC-SA 4.0, for non-commercial use only.",
    .renderFailed: "The blur could not be made.",
    .picture: "Picture", .depthMapMode: "Depth map", .refocusMode: "Refocus", .resetCurve: "Reset",
    .curve: "Curve", .lens: "Lens", .maxBlur: "Largest blur", .diaphragm: "Diaphragm", .round: "Round",
    .blades: "%d blades", .rotation: "Rotation", .catEye: "Cat's eye", .highlights: "Lights",
    .highlightsHint: "Lights gives the brightest points more weight in the blur, so lamps stay bright discs; flat areas do not change.",
    .depthCurveHint: "Model depth (left far) to level. Drag points; double-click adds or removes one.",
    .blurCurveHint: "Blur for each level, far to near. Click the picture to move the focus: the curve follows.",
  ]
  private static let it: [Key: String] = [
    .title: "Refocus", .dropHere: "Trascina qui un'immagine", .choose: "Scegli…",
    .unreadableImage: "Non riesco a leggere questa immagine.", .noPicture: "Quello non era un'immagine.",
    .modelMissing: "Il modello di profondità non è ancora su questo Mac: scaricalo prima.",
    .modelDamaged: "Il modello di profondità è danneggiato: scaricalo di nuovo.",
    .downloadModel: "Scarica il modello di profondità (670 MB)", .downloading: "Scarico… %d%%",
    .downloadFailed: "Lo scarico non è riuscito: %@", .working: "Sto lavorando…",
    .saveToResults: "Salva nei Risultati", .saveToDesktop: "Salva sul Desktop", .addedToResults: "Aggiunta ai Risultati.",
    .savedDesktop: "Salvata sul Desktop come %@.", .saveFailed: "Non sono riuscito a salvare l'immagine: %@",
    .notAnswered: "Nessuna risposta dall'app.", .noFolder: "Ancora nessuna cartella delle immagini: accendi prima il plug-in.",
    .resultDescription: "Refocus: fuoco al %d%% in orizzontale e al %d%% in verticale.",
    .resultNotAdded: "Non sono riuscito ad aggiungere l'immagine ai Risultati: %@",
    .depthModel: "Modello di profondità", .downloadMoGe: "Scarica MoGe-3 (660 MB)",
    .mogeLicence: "MoGe-3: i suoi pesi sono CC BY-NC-SA 4.0, solo per uso non commerciale.",
    .renderFailed: "Non sono riuscito a fare la sfocatura.",
    .picture: "Immagine", .depthMapMode: "Mappa di profondità", .refocusMode: "Refocus", .resetCurve: "Ripristina",
    .curve: "Curva", .lens: "Obiettivo", .maxBlur: "Sfocatura massima", .diaphragm: "Diaframma", .round: "Tondo",
    .blades: "%d lamelle", .rotation: "Rotazione", .catEye: "Occhio di gatto", .highlights: "Luci",
    .highlightsHint: "Luci dà più peso ai punti più chiari nella sfocatura, così le lampade restano dischi luminosi; le zone uniformi non cambiano.",
    .depthCurveHint: "Dalla profondità del modello (a sinistra il lontano) ai livelli. Trascina i punti; doppio clic ne aggiunge o toglie uno.",
    .blurCurveHint: "Sfocatura di ogni livello, dal fondo al primo piano. Il clic sull'immagine sposta il fuoco e la curva lo segue.",
  ]
}
