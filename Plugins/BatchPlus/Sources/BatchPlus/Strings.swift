import Foundation

/// The words of the plug-in, in Italian and English. A plug-in bundle holds only its library, so there are no
/// `.strings` files: the table is here.
enum L {
  enum Key: CaseIterable {
    case modeParameters, modePrompts, parametersTitle
    case model, size, steps, guidance, guidanceRow, sampler, shift, cfgZero, cfgZeroSteps, seed, batch, lora, advanced
    case yes, no, auto, random
    case samplerVary, scheduler, schedulerOwn
    case passLoRAs, addLoRA, removeLoRA, searchLoRA, noLoRA, loraUnavailable, loraWeight
    case schedulerIgnoredServer, schedulerIgnoredSubstep, allPasses
    case increment, passes, fixedSeed, preview, pass
    case shiftAutoNote, passesWarning, previewNote
    case needsNewApp, noParameters, noIncrements, invalidIncrement
    case promptsHint, promptsCount, promptsFew, shuffle, reshuffle, pairing, inOrder, combinations, tooManyCombinations
    case send, sending
    case sent, sentWithConflicts, notAnswered
    case pipelineName, promptTitle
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
    .parametersTitle: "Parameters", .modeParameters: "Parameters", .modePrompts: "Prompts",
    .model: "Model", .size: "Size", .steps: "Steps", .guidance: "Guidance", .guidanceRow: "Guidance (CFG)", .sampler: "Sampler", .shift: "Shift",
    .cfgZero: "CFG-Zero*", .cfgZeroSteps: "CFG-Zero* initial steps", .seed: "Seed", .batch: "Batch", .lora: "LoRA weight",
    .advanced: "Advanced",
    .yes: "yes", .no: "no", .auto: "auto", .random: "random",
    .samplerVary: "Vary…", .scheduler: "Scheduler", .schedulerOwn: "Own",
    .passLoRAs: "LoRAs of each pass", .allPasses: "All passes", .addLoRA: "Add a LoRA", .removeLoRA: "Remove", .searchLoRA: "Search…",
    .noLoRA: "No LoRA for this model", .loraUnavailable: "not available", .loraWeight: "Weight",
    .schedulerIgnoredServer: "This server ignores the scheduler: it needs DT Hub's own.",
    .schedulerIgnoredSubstep: "Substep samplers ignore the scheduler (pass %@).",
    .increment: "Increment", .passes: "Passes", .fixedSeed: "Fixed seed", .preview: "Preview", .pass: "Pass %d",
    .shiftAutoNote: "Draw Things ignores the shift", .passesWarning: "That is a long series: %d RUNs.",
    .previewNote: "Values outside the allowed range are brought back into it by the app.",
    .needsNewApp: "Update DT Hub to use the Parameters mode.", .noParameters: "Waiting for the parameters of the tab…",
    .noIncrements: "Choose at least an increment, a sampler, a scheduler or a LoRA.", .invalidIncrement: "An increment is not valid.",
    .promptsHint: "You can write separate prompts by enclosing each one between < and >.\nOr create one or more lists of terms inside a prompt. Write each list like this: <term1 | term2 | term3>",
    .promptsCount: "%d pass(es)", .promptsFew: "At least two passes are needed: use a list with two terms or more.", .shuffle: "Shuffle", .reshuffle: "Shuffle again",
    .pairing: "Pairing", .inOrder: "In order", .combinations: "All combinations",
    .tooManyCombinations: "More than %d combinations: use fewer lists or terms.",
    .send: "Send the series", .sending: "Sending…",
    .sent: "Sent.", .sentWithConflicts: "Sent. %d conflict(s) waiting in the app.", .notAnswered: "No answer from the app.",
    .pipelineName: "Batch plus", .promptTitle: "Prompt %d",
  ]

  private static let it: [Key: String] = [
    .parametersTitle: "Parametri", .modeParameters: "Parametri", .modePrompts: "Prompt",
    .model: "Modello", .size: "Dimensioni", .steps: "Passi", .guidance: "Guidance", .guidanceRow: "Guidance (CFG)", .sampler: "Sampler", .shift: "Shift",
    .cfgZero: "CFG-Zero*", .cfgZeroSteps: "Passi iniziali CFG-Zero*", .seed: "Seed", .batch: "Batch", .lora: "Peso LoRA",
    .advanced: "Avanzate",
    .yes: "sì", .no: "no", .auto: "auto", .random: "casuale",
    .samplerVary: "Varia…", .scheduler: "Scheduler", .schedulerOwn: "Proprio",
    .passLoRAs: "LoRA per passaggio", .allPasses: "Tutti i passaggi", .addLoRA: "Aggiungi un LoRA", .removeLoRA: "Togli", .searchLoRA: "Cerca…",
    .noLoRA: "Nessun LoRA per questo modello", .loraUnavailable: "non disponibile", .loraWeight: "Peso",
    .schedulerIgnoredServer: "Questo server ignora lo scheduler: serve quello di DT Hub.",
    .schedulerIgnoredSubstep: "I sampler Substep ignorano lo scheduler (passaggio %@).",
    .increment: "Incremento", .passes: "Passaggi", .fixedSeed: "Seed fisso", .preview: "Anteprima", .pass: "Passaggio %d",
    .shiftAutoNote: "Draw Things ignora lo shift", .passesWarning: "È una serie lunga: %d RUN.",
    .previewNote: "I valori fuori limite vengono riportati nei limiti dall'app.",
    .needsNewApp: "Aggiorna DT Hub per usare la modalità Parametri.", .noParameters: "In attesa dei parametri della scheda…",
    .noIncrements: "Scegli almeno un incremento, un sampler, uno scheduler o un LoRA.", .invalidIncrement: "Un incremento non è valido.",
    .promptsHint: "Puoi scrivere prompt separati racchiudendo ognuno tra < e >.\nOppure creare uno o più elenchi di termini in un prompt. Ogni elenco va scritto così <termine1 | termine2 | termine3>",
    .promptsCount: "%d passaggi", .promptsFew: "Servono almeno due passaggi: usa un elenco con due o più termini.", .shuffle: "Mescola", .reshuffle: "Rimescola",
    .pairing: "Abbinamento", .inOrder: "In ordine", .combinations: "Tutte le combinazioni",
    .tooManyCombinations: "Più di %d combinazioni: riduci elenchi o termini.",
    .send: "Invia la serie", .sending: "Invio…",
    .sent: "Inviato.", .sentWithConflicts: "Inviato. %d conflitti in attesa nell'app.", .notAnswered: "Nessuna risposta dall'app.",
    .pipelineName: "Batch plus", .promptTitle: "Prompt %d",
  ]
}
