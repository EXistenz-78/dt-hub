# Batch plus: all combinations (Prompts mode)

**Why.** `<A1|A2|A3> … <B1|B2|B3>` gives 3 passes today; the user also wants all 9.

**Approaches.** (1) Three radio buttons — In order / Shuffle / All combinations — chosen: the choices exclude each other.
(2) A second checkbox next to Shuffle: smaller, but "both on" would need explaining.

**Behaviour.**
- All combinations: the last list changes at every pass, the first one slowest. Shuffle does not apply to it.
- From 20 passes the tab shows the "long series" warning (all pairings); it does not block.
- Added while reading the code (builder's call): a ceiling of 1000 combinations (the preview is computed live), a
  scrollable preview when it does not fit, and `get_status` listing at most the first 50 prompts.
- MCP: `pairing` = `in_order` | `shuffle` | `combinations`; the `shuffle` boolean keeps working.
- A saved state with `shuffle: true` loads as Shuffle. Plug-in version 1.4.

**Not in scope.** Parameters mode; shuffling the order of the combinations.
