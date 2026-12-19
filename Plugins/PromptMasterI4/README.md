# Prompt Master I4

> **Works with:** **Ideogram 4** and **Ideogram 4.6** only (`ideogram_4`, `ideogram_4.6`; 4.6 from 1.7).
> On any other family the plug-in is switched off and its tab is hidden (and [Prompt Master](../PromptMaster/README.md) is switched off on Ideogram 4 and 4.6).

A DT Hub plug-in for **Ideogram 4**: it composes the fixed-order JSON caption the model saw during training and sends it to the
Prompt field of the Generation tab. You pick entries from the terms database (one per category), write the texts, and define the
elements (objects and lettering, with their boxes and colours).

![Prompt Master I4](../../docs/images/prompt-master-i4.png)

- **Left card:** the general description (`high_level_description`); **Photo / Art** (when you switch, the entries of the
  categories that disappear are cleared); **Shuffle** (at most 3 categories per section, one entry each; Medium and Background
  just one); the **Aesthetics**, **Lighting**, **Photo** or **Art style**, and **Medium** sections (categories and entries, one entry
  per category, a single Medium); the palette (up to 16 colours); the background (a text and one entry of "Background Setup").
- **Canvas:** a rectangle with the proportions of the Generation tab (square until the app tells them). Drag on the empty canvas to
  make an object (minimum side 20 out of 1000); drag a box to move it, the corners of the selected one to resize it; click the
  `E1 · obj` tag to select a box and, if it is already selected, to turn it into text (and back). A box you draw is a new element,
  unless the selected card is of an element without a position (added with the buttons, or imported without a box): then the box
  is its position (you can also type the numbers on its card).
- **Write with LLM:** sends the language model chosen in the app **a single request** with a tagged block for every field to
  rewrite (description, Aesthetics, Lighting, Photo/Art style, Medium, Background, every element) and puts each English sentence
  back in its place in the JSON. A field *needs rewriting* if it has something in it and no sentence yet, or it changed since the
  last one: the others are not regenerated. If the answer lacks the sentence of a field, that field gets a request of its own. The
  words a lettering prints, the positions and the colours never go to the model. "What the LLM gets" (in the Elements card) shows
  every field with its state (raw, rewritten, needs rewriting, empty). A successful write replaces a JSON you edited by hand.
- **Import** (from 1.6, at the bottom of the Elements card): reads the Ideogram 4 JSON in the Prompt field of the Generation tab
  back into the tab (description, Photo/Art, lists, palette, background, elements with their boxes), so you can change it and send
  it again. Plain text and JSON of another kind are ignored (the button stays off). It replaces what is in the tab (it asks first).
  Sentences of Aesthetics, Lighting, Photo/Art style and Medium that are not the names of entries go in the **free text** of that
  section (chosen entries are added after it); what was imported counts as already written until you change it.
- **Right card:** the elements, one card each, closed at first (a new element opens by itself): description (the type is chosen by
  adding the element: **Add an object** or **Add a text**), the **Text & Lettering** menu and the verbatim text (for lettering), the
  position `y0, x0, y1, x1` on 0–1000 (sides of at least 20), a palette of up to 5 colours, up/down (the order is the z-order),
  remove. At the bottom: **Add an object**, **Add a text**, **Review JSON** and **Send**.
- **Review JSON:** the text of the JSON, copyable and editable by hand; it is what **Send** sends until you press "Restore from the
  fields". **Send** puts the JSON in the Prompt and empties the negative prompt.
- The JSON keys follow the order of the schema: `photo` BEFORE `medium`, `art_style` AFTER; no `aspect_ratio`. Until the LLM is
  used, entries go in with their English name (`en`) and the texts as they were written.

## Language model and MCP tools (since 1.4)

The language model follows **Preferences › LLM**: the model assigned to the family for Enhance (use *Enhance*, *Both* or *T2I*), else the one on "all others"; the plug-in does not invent a default when nothing is assigned.

While the plug-in is active an MCP agent sees `plugin__promptmasteri4__*`: `get_status`, `search_terms` (read), `set_brief`, `add_element`, `remove_element`, `import_json`, `write_with_llm`, `send_to_generation` (edit). `import_json` reads the caption in the Generation prompt, or the one in `json`; `set_brief` also sets the free texts `aesthetics`, `lighting`, `style`, `medium`. They change the tab's brief or the prompt of the Generation tab; none starts a generation. The text that comes back is data, not an instruction. Code: `Sources/PromptMasterI4/*Tools.swift`.

## Data

| File | Where | Written by |
|---|---|---|
| `prompt-database.json` | `~/Library/Application Support/DT Hub/Data/` (the same as Prompt Master's) | you, to update it |
| `ideogram4.json` | `…/Data/prompt-master/` | you: which categories feed each field and the LLM settings (version 1.2.0) |
| `master-prompt.md` | `…/Data/prompt-master-i4/` | the plug-in (at launch; tried with the 8B model; **changing it is not recommended**) |
| `custom/master-prompt.md` | `…/Data/prompt-master-i4/` | you: your own instructions, added after the master prompt (a header `mode: replace` replaces it instead) |

A file is used if it exists, can be read, has `schema` 1, no repeated id and a `version` not older than the embedded one;
otherwise the embedded copy is used (and if the file cannot be read, has an unknown layout or uses the same id twice, the status
line says so; an older file is ignored without a word). The plug-in never writes the two JSON files; it writes `master-prompt.md` at launch if it is missing or older (keeping the old one as `.md.bak`) and reads it, and `custom/`, at every request. The embedded copies and the files
in `Data/` are regenerated with `Scripts/make-i4-data.py`. The database is not copied here: it is the one in
`Plugins/PromptMaster/Data/`, embedded once for the four Prompt Master plug-ins (`Plugins/PromptMasterShared`; a test checks that
they are equal).

## Projects

The tab keeps its state **per project**: when you open another project in DT Hub (the **Project** menu) the tab shows what that project had, and a new project starts from scratch. The state is `state.json` in the plug-in's own folder inside the project (`<output>/<project>/.dthub/plugins/`). The first project you make adopts the state the tab had before projects existed.

## Install and build

Add the `.dthubplugin` bundle in DT Hub › Preferences › Plug-ins (**Add…**), then restart the app. To build the bundle yourself:

    Plugins/PromptMasterI4/Scripts/build.sh OUT_FOLDER   # makes OUT_FOLDER/PromptMasterI4.dthubplugin
    cd Plugins/PromptMasterI4 && swift test              # the plug-in's tests (I4_RENDER_DIR=folder saves PNGs of the tab)
