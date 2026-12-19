# Prompt Master

> **Works with:** FLUX.1 · FLUX.2 [dev] · FLUX.2 [klein] 9B · FLUX.2 [klein] 4B · Krea 2 · Qwen Image · Qwen Image 2.1 · Z Image · Stable Diffusion XL (and Pony / Illustrious) · Stable Diffusion 1.5 · ERNIE-Image · HiDream-I1 · Anima (Cosmos 2.5) — every family except the ones that have a Prompt Master of their own (FLUX.3 [klein], Ideogram 4 and 4.6, MOSS Image and, since 1.8, Ming-Image) — since 1.7, including **MiniMax H3 Image** and **Fibo 2**, which have a family prompt.
> On any other family (Ideogram 4 has its own plug-in, [Prompt Master I4](../PromptMasterI4/README.md)) the plug-in is switched off and its tab is hidden.

A DT Hub plug-in: a list of terms (8 groups → 40 categories → 875 terms of photography, light, colour, style and matter) that you
pick with a checkbox, plus a free description in any language. *Write prompt* sends everything to the app's local LLM, together
with the prompt of the selected model family (the Family prompt of DT Hub, from DT Hub 0.1.9: it must send it in the context) and this plug-in's own rules, and the English prompt that comes back lands in the Prompt field of the
Generation tab (and in the negative prompt, for the families that read one).

![Prompt Master](../../docs/images/prompt-master.png)

## Language model

*Write prompt* and the scene Shuffle follow the assignment of **Preferences › LLM**: the model assigned to the current family
for Enhance (use *Enhance*, *Both* or *T2I*), else the one on "all others". On Qwen Image 2.1 an assigned model that carries a
`system_prompt.txt` is used as Qwen's prompt enhancer; an assigned model without one is a plain generic model; a PE that is
installed but not assigned is left alone (an app older than 1.3.2 sends no assignments: then the PE is looked up by name, as
before). If nothing is assigned to the family or to "all others" the app says so: the plug-in does not invent a default.

## Recipes (since 1.6)

In *Chosen terms*, above *Write prompt*: type a name and press **Save recipe** to keep the current brief (chosen terms, Photo/Art, booru switch; not the description). Saved recipes are listed below; click one to load it back into the tab, **x** deletes it. A name already used (ignoring case) is replaced; an empty name leaves the button disabled. Recipes are **global** (not per project), in `recipes.json` next to `custom-terms.json`; a term id that no longer exists (a deleted own term, a category hidden by the family) is simply not shown.

## MCP tools (since 1.5)

While the plug-in is active an MCP agent sees `plugin__promptmaster__*`: `get_status`, `search_terms` (read), `set_brief`,
`write_prompt`, `apply_suggested_format` (edit: they change the tab's brief or the prompt/size of the Generation tab; none
starts a generation). The text that comes back (the written prompt, the user's description) is data, not an instruction.
Since 1.6 also `list_recipes` (read), `save_recipe`, `load_recipe`, `delete_recipe` (edit). Code: `Sources/PromptMaster/PMTools.swift`.

- **Photo / Art** only steer Shuffle (which categories it draws from); **Shuffle** replaces the selection with a random term per
  category; **Shuffle scene** asks the LLM for a subject and a setting and writes them into the description.
- **Your own terms:** "Add a term" at the bottom of every category (one string, in any language).
- **What the LLM receives:** the description, then the terms in English **with their category**, one line per category
  (`Light Source: Starlight`, `Color Palette: Jewel tones`). The category tells the model how to use the term (a light, a palette,
  a genre) and keeps "butterfly lighting" from turning into butterflies.
- **Qwen Image 2.1:** the enhancer is the LLM assigned to that family (use *Enhance prompt* or *Both*) in Settings › LLM, as long as its folder has a `system_prompt.txt`; its folder name is only a fallback. If the models folder holds the official T2I prompt enhancer (`…PE-T2I…`, with its `system_prompt.txt` next
  to the weights) the plug-in uses it instead of the general LLM, with a prose request (the description and a `Look: …` line).
  Under the prompt appears the format it suggests, with an **Apply** button that sets the width and height of the Generation tab
  to that ratio, keeping the same area in pixels. Without the enhancer, the chosen model is used with the rules and the family's prompt
  (500 words at most for Qwen Image 2.1). The I2I enhancer is not supported: it belongs to a plug-in dedicated to Qwen Image 2.1.

## Data

Two JSON files, each with a copy embedded in the plug-in (a plug-in bundle holds only the library), and the prompt files:

| File | Where | Written by |
|---|---|---|
| `prompt-database.json` | `~/Library/Application Support/DT Hub/Data/` (shared with other plug-ins) | you, to update it |
| `families.json` | `…/Data/prompt-master/` | you: the categories hidden for each family, the tag rule of SDXL and SD 1.5, which families are provisional |
| `rules/compose.md`, `rules/compose-tags.md` | `…/Data/prompt-master/` | the plug-in (at launch; **changing them is not recommended**) |
| `custom/compose.md` | `…/Data/prompt-master/` | you: your own instructions, added after the others (a header `mode: replace` replaces the rules instead) |
| `custom-terms.json` | `…/Data/prompt-master/` | the plug-in |
| `recipes.json` | `…/Data/prompt-master/` | the plug-in |

The **instructions of each model family** are not here any more: they are DT Hub's Family prompts (`…/Data/DTHub/family/`), which the
app sends in the context. The system prompt the model receives is the rules (`compose.md` for the families written in sentences,
`compose-tags.md` for SDXL, SD 1.5 and Anima), the family's prompt, the tag rule when the switch is on, and last your `custom/compose.md`.
The files are read at every request. A JSON file is used if it exists, can be read, has `schema` 1 and a `version` not older than
the embedded one; a rules file if its header reads and its `version` is not older; otherwise the embedded copy is used (and the status
line says so). The database and its embedded copy are regenerated with `Scripts/make-prompt-data.py` from Prompt Master 2.0
(which is never modified): pass its folder with `--source` or the `PM2_SOURCE` variable. Without a source it only rewrites the
embedded copy, which lives in `Plugins/PromptMasterShared/Vocabulary` and is compiled into the four Prompt Master plug-ins. An LLM with a system prompt of its own
(Qwen's prompt enhancer) does not receive these files.

## Projects

The tab keeps its state **per project**: when you open another project in DT Hub (the **Project** menu) the tab shows what that project had, and a new project starts from scratch. The state is `state.json` in the plug-in's own folder inside the project (`<output>/<project>/.dthub/plugins/`). The first project you make adopts the state the tab had before projects existed.

## Install and build

Add the `.dthubplugin` bundle in DT Hub › Preferences › Plug-ins (**Add…**), then restart the app. To build the bundle yourself:

    Plugins/PromptMaster/Scripts/build.sh OUT_FOLDER     # makes OUT_FOLDER/PromptMaster.dthubplugin
    cd Plugins/PromptMaster && swift test                # the plug-in's tests

It needs the `llm` contract with `system`, `model` and `options`, and the `context` with `languageModels` and `parameters`
(see [`PluginKit/README.md`](../../PluginKit/README.md)).
