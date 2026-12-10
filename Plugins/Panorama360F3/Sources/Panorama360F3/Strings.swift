import Foundation

/// The words of the plug-in, in Italian and English. A plug-in bundle holds only its library, so there are no `.strings` files: the table is here.
enum L {
  enum Key: CaseIterable {
    case moodboardTitle, add, toggleVisible, delete, unreadableFile, openProjectFirst, dropHere, imageMissing
    case promptTitle, promptPlaceholder, improve, improving, undo, emptyDescription, answerNotEnglish, answerRejected, improveStale
    case sizeLabel, sizeUp, sizeDown
    case send, noVisibleImage, sendFailed, noAnswerFromApp, pipelineName, pipelineReady, modelNote, pipelineNamePlain, pipelineReadyPlain, runDonePlain, resultNative
    case resultCorrected, resultRaw, runStopped, runClosed, runFailed, runNoPicture, runWrongSize, runUnreadable, runDone
    case viewerTitle, fixSeam, seamNoResult, seamUnreadable, seamNotTwoToOne, seamSize, seamTooBig, seamPipelineName, seamReady
    case noResultYet, resetView, dropResult
    case extract, actionStart, actionMoodboard, actionSave, actionPanorama, cutoutNothing, putBackOff, montageDescription
    case putBackNoCutout, putBackNoPatch, putBackWrongProportion, putBackPatchMissing, putBackNoPanorama, putBackPanoramaMissing
  }

  static var systemIsItalian: Bool { Locale.preferredLanguages.first?.hasPrefix("it") ?? false }

  static func text(_ key: Key, italian: Bool = systemIsItalian) -> String { (italian ? it : en)[key] ?? en[key] ?? "\(key)" }

  /// Whether the word is in the table of that language (the tests check both are complete).
  static func isDefined(_ key: Key, italian: Bool) -> Bool { (italian ? it : en)[key] != nil }

  static func format(_ key: Key, _ args: CVarArg..., italian: Bool = systemIsItalian) -> String {
    String(format: text(key, italian: italian), arguments: args)
  }

  private static let en: [Key: String] = [
    .moodboardTitle: "Moodboard", .add: "Add picture", .toggleVisible: "Show or hide", .delete: "Delete",
    .unreadableFile: "“%@” could not be read.", .openProjectFirst: "Open a project first.", .dropHere: "Drop pictures here",
    .imageMissing: "The file of “%@” is gone: remove it and add it again.",
    .promptTitle: "Prompt", .promptPlaceholder: "Describe the place (light, season, style): optional",
    .improve: "Improve prompt", .improving: "Improving…", .undo: "Undo",
    .emptyDescription: "Write a few words first, or add a picture.", .answerNotEnglish: "The model did not answer in English: try again.",
    .answerRejected: "The model's answer cannot be used: try again.", .improveStale: "The text changed meanwhile: the answer was dropped.",
    .sizeLabel: "Size", .sizeUp: "Larger", .sizeDown: "Smaller",
    .send: "Send to Generation", .noVisibleImage: "Add at least one picture (and leave its eye on).",
    .sendFailed: "The pictures could not be prepared.", .noAnswerFromApp: "DT Hub did not answer.",
    .pipelineName: "Pano 360 F3 · Seamless", .pipelineReady: "Ready: press RUN in DT Hub.",
    .pipelineNamePlain: "Pano 360 F3", .pipelineReadyPlain: "Ready without the seamless tiling (it needs DT Hub's own server): press RUN, then use «Fix the seam» in the Viewer.",
    .runDonePlain: "Done: the panorama is in the Results. Its seam is open: use «Fix the seam» in the Viewer.",
    .resultNative: "Pano 360 F3 · seamless in one pass",
    .modelNote: "Ready: the presets were saved with the model «%@»: choose it in the DT Hub header, then press RUN.",
    .resultCorrected: "Pano 360 F3 · seam corrected", .resultRaw: "Pano 360 F3 · without the seam correction",
    .runStopped: "Stopped: nothing was changed.", .runClosed: "The run was closed: nothing was changed.",
    .runFailed: "The pass failed: nothing was changed.", .runNoPicture: "DT Hub did not send the picture it made.",
    .runWrongSize: "The picture made is not the size of the pass (is HiRes on in the preset?).",
    .runUnreadable: "The picture made cannot be read.", .runDone: "Done: the panorama is in the Results.",
    .viewerTitle: "Viewer", .fixSeam: "Fix the seam", .seamNoResult: "There is no result to fix yet.",
    .seamUnreadable: "The picture's file cannot be read.", .seamNotTwoToOne: "The picture is not 2:1.",
    .seamSize: "The height of the picture is not a multiple of 64.", .seamTooBig: "The picture is too tall: the limit is 4096 px.",
    .seamPipelineName: "Pano 360 F3 · seam", .seamReady: "Ready: press RUN in DT Hub.",
    .noResultYet: "No panorama yet", .resetView: "Look straight ahead", .dropResult: "Drop a picture to look at it",
    .extract: "Extract", .actionStart: "Use as start image", .actionMoodboard: "Add to Moodboard", .actionSave: "Save…",
    .actionPanorama: "Put back in the panorama (goes to the Results)", .cutoutNothing: "Extract the view first.",
    .putBackOff: "The retouch cannot be put back.", .montageDescription: "Montage · cutout put back at yaw %.0f° pitch %.0f° FOV %.0f°",
    .putBackNoCutout: "Extract a view first.", .putBackNoPatch: "Make the retouch first: a RUN on the cutout.",
    .putBackWrongProportion: "The retouch is not 4:3 like the cutout: make it at the size of the cutout.",
    .putBackPatchMissing: "The retouch's file cannot be read.",
    .putBackNoPanorama: "There was no result when the cutout was taken, so there is no panorama to paste it on.",
    .putBackPanoramaMissing: "The panorama the cutout was taken from is not there any more.",
  ]

  private static let it: [Key: String] = [
    .moodboardTitle: "Moodboard", .add: "Aggiungi immagine", .toggleVisible: "Mostra o nascondi", .delete: "Elimina",
    .unreadableFile: "«%@» non si può leggere.", .openProjectFirst: "Apri prima un progetto.", .dropHere: "Trascina qui le immagini",
    .imageMissing: "Il file di «%@» non c'è più: toglila e aggiungila di nuovo.",
    .promptTitle: "Prompt", .promptPlaceholder: "Descrivi il luogo (luce, stagione, stile): facoltativo",
    .improve: "Migliora prompt", .improving: "Miglioro…", .undo: "Annulla",
    .emptyDescription: "Scrivi prima qualche parola, oppure aggiungi un'immagine.",
    .answerNotEnglish: "Il modello non ha risposto in inglese: riprova.", .answerRejected: "La risposta del modello non è utilizzabile: riprova.",
    .improveStale: "Il testo è cambiato nel frattempo: la risposta è stata scartata.",
    .sizeLabel: "Dimensione", .sizeUp: "Più grande", .sizeDown: "Più piccola",
    .send: "Invia a generazione", .noVisibleImage: "Aggiungi almeno un'immagine (con l'occhio acceso).",
    .sendFailed: "Non è stato possibile preparare le immagini.", .noAnswerFromApp: "DT Hub non ha risposto.",
    .pipelineName: "Pano 360 F3 · Seamless", .pipelineReady: "Pronto: premi RUN in DT Hub.",
    .pipelineNamePlain: "Pano 360 F3", .pipelineReadyPlain: "Pronto senza seamless (serve il server di DT Hub): premi RUN, poi usa «Correggi giunzione» nel Visore.",
    .runDonePlain: "Fatto: il panorama è nei Risultati. La giunzione è aperta: usa «Correggi giunzione» nel Visore.",
    .resultNative: "Pano 360 F3 · giunzione chiusa in un passo",
    .modelNote: "Pronto: i preset sono stati salvati con il modello «%@»: sceglilo nell'intestazione di DT Hub, poi premi RUN.",
    .resultCorrected: "Pano 360 F3 · giunzione corretta", .resultRaw: "Pano 360 F3 · senza correzione della giunzione",
    .runStopped: "Fermato: non è cambiato nulla.", .runClosed: "L'esecuzione è stata chiusa: non è cambiato nulla.",
    .runFailed: "Il passo è fallito: non è cambiato nulla.", .runNoPicture: "DT Hub non ha mandato l'immagine che ha fatto.",
    .runWrongSize: "L'immagine fatta non ha la dimensione del passo (HiRes è acceso nel preset?).",
    .runUnreadable: "L'immagine fatta non si può leggere.", .runDone: "Fatto: il panorama è nei Risultati.",
    .viewerTitle: "Visore", .fixSeam: "Correggi giunzione", .seamNoResult: "Non c'è ancora un risultato da correggere.",
    .seamUnreadable: "Il file dell'immagine non si può leggere.", .seamNotTwoToOne: "L'immagine non è 2:1.",
    .seamSize: "L'altezza dell'immagine non è un multiplo di 64.", .seamTooBig: "L'immagine è troppo alta: il limite è 4096 px.",
    .seamPipelineName: "Pano 360 F3 · giunzione", .seamReady: "Pronto: premi RUN in DT Hub.",
    .noResultYet: "Ancora nessun panorama", .resetView: "Guarda dritto davanti", .dropResult: "Trascina un'immagine per guardarla",
    .extract: "Estrai", .actionStart: "Usa come immagine di partenza", .actionMoodboard: "Aggiungi al Moodboard", .actionSave: "Salva…",
    .actionPanorama: "Rimetti nel panorama (va ai Risultati)", .cutoutNothing: "Estrai prima la vista.",
    .putBackOff: "Il ritocco non si può rimettere.", .montageDescription: "Montaggio · ritaglio rimesso a yaw %.0f° pitch %.0f° FOV %.0f°",
    .putBackNoCutout: "Estrai prima una vista.", .putBackNoPatch: "Fai prima il ritocco: un RUN sul ritaglio.",
    .putBackWrongProportion: "Il ritocco non è 4:3 come il ritaglio: fallo alla dimensione del ritaglio.",
    .putBackPatchMissing: "Il file del ritocco non si legge.",
    .putBackNoPanorama: "Quando hai estratto non c'era un risultato: non c'è un panorama su cui incollarlo.",
    .putBackPanoramaMissing: "Il panorama da cui hai estratto non c'è più.",
  ]
}
