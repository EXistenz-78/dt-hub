import Foundation

/// The words of the plug-in, in Italian and English. A plug-in bundle holds only its library, so there are no
/// `.strings` files: the table is here.
enum L {
  enum Key: CaseIterable {
    case dropHere, open, image, mode, depth, pose, mapsPlaceholder
    case create, sendToMoodboard, downloadModel, redownload, cancel, downloading
    case depthMissing, creating, created, sent, sentWithConflicts, sentWithProblems
    case noFolder, notAnswered, unreadableImage, noPerson, poseOnlyBecauseNoModel
    case downloadPoseModel, redownloadPoseModel, poseModelDamaged
    case downloadFailed, modelDamaged, noMapsToSend, writeFailed, saveToDesktop, savedDesktop, saveFailed
    case active, inactive
    case normal, depthModelLabel, downloadNormalModel, redownloadNormalModel, normalMissing, normalModelMissing
    case normalModelDamaged, depthSkipped, normalFailed, updateDepthModel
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
    .dropHere: "Drop an image here", .open: "Open…", .image: "Image", .mode: "Maps",
    .mapsPlaceholder: "The maps appear here.",
    .depth: "Depth", .pose: "Pose",
    .create: "Create", .sendToMoodboard: "Send to the Moodboard",
    .downloadModel: "Download the depth model (670 MB)", .redownload: "Download the depth model again", .cancel: "Cancel",
    .downloading: "Downloading… %d%%",
    .depthMissing: "The depth model is not on this Mac yet: download it first.",
    .creating: "Working…", .created: "Done.",
    .sent: "Sent.", .sentWithConflicts: "Sent. %d conflict(s) waiting in the app.",
    .sentWithProblems: "Sent. The app says: %@",
    .noFolder: "No picture folder yet: switch the plug-in on first.",
    .notAnswered: "No answer from the app.",
    .unreadableImage: "This image could not be read.",
    .noPerson: "No person found in the image: no pose.",
    .poseOnlyBecauseNoModel: "The depth model is missing: only the pose was created.",
    .downloadPoseModel: "Download the full-pose model (64 MB)",
    .redownloadPoseModel: "Download the full-pose model again",
    .poseModelDamaged: "The full-pose model on disk does not work: the pose was made with Vision (body only). Download it again.",
    .downloadFailed: "The download failed: %@",
    .modelDamaged: "The depth model on disk does not open: download it again.",
    .noMapsToSend: "Nothing to send yet: press Create first.",
    .writeFailed: "The pictures could not be written to the picture folder.",
    .saveToDesktop: "Save to Desktop", .savedDesktop: "Saved to Desktop as %@.",
    .saveFailed: "Could not save to Desktop.",
    .active: "active", .inactive: "not active",
    .normal: "Normals", .depthModelLabel: "Depth model",
    .downloadNormalModel: "Download MoGe-3 (660 MB)", .redownloadNormalModel: "Download MoGe-3 again",
    .normalMissing: "MoGe-3 is not on this Mac yet: download it first.",
    .normalModelMissing: "MoGe-3 is missing: what it makes (normals, its depth) was skipped.",
    .normalModelDamaged: "MoGe-3 on disk does not work: download it again.",
    .depthSkipped: "The depth model is missing: no depth map.",
    .updateDepthModel: "Update the depth model (670 MB)",
    .normalFailed: "MoGe-3 could not make its maps this time: try again.",
  ]

  private static let it: [Key: String] = [
    .dropHere: "Trascina qui un'immagine", .open: "Apri…", .image: "Immagine", .mode: "Mappe",
    .mapsPlaceholder: "Le mappe compaiono qui.",
    .depth: "Depth", .pose: "Posa",
    .create: "Crea", .sendToMoodboard: "Manda al Moodboard",
    .downloadModel: "Scarica il modello della depth (670 MB)", .redownload: "Scarica di nuovo il modello della depth", .cancel: "Annulla",
    .downloading: "Scarico… %d%%",
    .depthMissing: "Il modello della depth non è ancora su questo Mac: prima scaricalo.",
    .creating: "Calcolo…", .created: "Fatto.",
    .sent: "Inviato.", .sentWithConflicts: "Inviato. %d conflitti in attesa nell'app.",
    .sentWithProblems: "Inviato. L'app dice: %@",
    .noFolder: "La cartella delle immagini non c'è ancora: prima accendi il plug-in.",
    .notAnswered: "Nessuna risposta dall'app.",
    .unreadableImage: "Non si è potuta leggere questa immagine.",
    .noPerson: "Nessuna persona trovata nell'immagine: niente posa.",
    .poseOnlyBecauseNoModel: "Manca il modello della depth: è stata creata solo la posa.",
    .downloadPoseModel: "Scarica il modello della posa completa (64 MB)",
    .redownloadPoseModel: "Scarica di nuovo il modello della posa completa",
    .poseModelDamaged: "Il modello della posa completa su disco non funziona: la posa è stata fatta con Vision (solo corpo). Scaricalo di nuovo.",
    .downloadFailed: "Il download non è riuscito: %@",
    .modelDamaged: "Il modello della depth su disco non si apre: scaricalo di nuovo.",
    .noMapsToSend: "Non c'è ancora niente da mandare: prima premi Crea.",
    .writeFailed: "Non si sono potute scrivere le immagini nella cartella delle immagini.",
    .saveToDesktop: "Salva sulla Scrivania", .savedDesktop: "Salvate sulla Scrivania come %@.",
    .saveFailed: "Non si è potuto salvare sulla Scrivania.",
    .active: "attivo", .inactive: "non attivo",
    .normal: "Normali", .depthModelLabel: "Modello della depth",
    .downloadNormalModel: "Scarica MoGe-3 (660 MB)", .redownloadNormalModel: "Scarica di nuovo MoGe-3",
    .normalMissing: "MoGe-3 non è ancora su questo Mac: prima scaricalo.",
    .normalModelMissing: "Manca MoGe-3: quello che fa lui (normali, la sua depth) è stato saltato.",
    .normalModelDamaged: "MoGe-3 su disco non funziona: scaricalo di nuovo.",
    .depthSkipped: "Manca il modello della depth: niente depth map.",
    .updateDepthModel: "Aggiorna il modello della depth (670 MB)",
    .normalFailed: "Stavolta MoGe-3 non è riuscito a fare le sue mappe: riprova.",
  ]
}
