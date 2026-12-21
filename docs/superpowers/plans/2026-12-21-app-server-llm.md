# App Server: Implementation Plan

**Goal:** DT Hub apre l'app scelta quando il Server API non risponde, poi invia la richiesta.
**Spec:** docs/superpowers/specs/2026-12-21-app-server-llm-design.md
**Execution:** nella sessione, test prima.

## Task 1: gestore (HubCore)
- `LanguageModelSettings.serverAppPath: String = ""`, `serverKnownModels: [String: Bool]` (id → legge immagini), decodifica tollerante.
- `LanguageModelManager.init(... launchServerApp: @escaping @MainActor (URL) async -> Bool, serverWait: Duration = .seconds(60), serverPoll: Duration = .seconds(1))`.
- `ensureServer() async`: solo con `.lmStudio` e un'app scelta; se il server risponde non fa nulla; un solo avvio alla volta.
- `respond(to:...modelNamed:)` la chiama; `PromptAssistant` ha un `prepare` chiamato con `working` gia' impostato.
- I plug-in, a server spento e app scelta, ricevono l'ultima lista conosciuta.
- Test: `LanguageModelManagerServerTests` (avvio e attesa; server acceso non apre; senza app errore immediato; scadenza; lista nota).

## Task 2: app
- `DTHubApp`: avvio con `NSWorkspace` (nascosto, senza attivare; niente se gia' aperta).
- `LanguagePreferencesView`: pulsante «App Server», nome, ✕, nota; stringhe it/en.
- Test dei pacchetti e build Debug.
