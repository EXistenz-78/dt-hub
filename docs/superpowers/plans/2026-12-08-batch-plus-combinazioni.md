# Batch plus: all combinations — plan

**Spec:** docs/superpowers/specs/2026-12-08-batch-plus-combinazioni-design.md. Executed natively, tests first.

1. `PromptTemplate`: `Pairing` (`inOrder="in_order"`, `shuffle`, `combinations`), `maxCombinations = 1000`,
   `prompts(from:pairing:seed:)` (empty over the ceiling), `passCount(_:pairing:)` (saturates at `Int.max`).
2. `BatchPlusSession.pairing` replaces `shuffle` (legacy decode); `BatchPlusState` blocker for the ceiling.
3. View (radio group, dice, warning, scrollable preview), strings, `BPTools` (`pairing`), README, version 1.4.
4. `swift test` in Plugins/BatchPlus and Packages; build the plug-in.
