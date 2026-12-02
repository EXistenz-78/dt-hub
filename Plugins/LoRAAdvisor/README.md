# LoRA Advisor

A plug-in for DT Hub with two things in one tab: a **visual list of your LoRAs**, each with a thumbnail and notes, and the **advice of the local LLM** on which ones suit what you want to generate. **Works with: all model families.** Needs DT Hub 0.2.2 or later; the trigger, category and turbo fields need the next DT Hub release (1.6.0 planned), and with an older app they are read-only (tools for agents: see below).

![LoRA Advisor](../../docs/images/lora-advisor.png)

The list matters more than the advice: it works without a language model.

## Your LoRAs (left)

Every LoRA of the server, grouped by family, the family of the current model first. Above the list a row of choices filters by **category**: All, Character, Style, Slider, Edit, Turbo, No category (one at a time, combined with the search and with the family groups; with a filter on, the families that have results are shown). A row shows the thumbnail, the name, its category in small type, the trigger word and weight (those of the app's LoRA manager) and the first line of the notes. Click a family's name to open or close it: all are closed at first except the current model's, which opens again whenever the model changes, and a search in the filter shows its results in every family. Click a row to open it: the **Notes** (one free text field), the **link** of the LoRA's page, the **Category** menu (the five categories, or none; choosing one is final: a later summary never changes it), the **Trigger** field (you can edit it; it is the trigger the LoRA manager, the Generation tab and **Add** use, and an empty field means no trigger) and, for a Turbo LoRA only, **Steps**, **Guidance** and **Shift** next to Min/Base/Max (empty = not given; once you type one, a later summary leaves these three alone); its thumbnail appears large on the card at the top right, with the **Thumbnail** menu (a file, the Control tab's start image, or none). Click its name to close it. You can also **drop a picture on a row** to make it its thumbnail: a file from the Finder, or a picture dragged from a browser when the browser hands over the picture itself (an address alone is not followed).

**Add** puts the LoRA on the Generation tab with its weight and trigger word. It is off for a LoRA of another family (LoRAs of different families cannot be mixed); a LoRA that is on the tab already says so.

Three steps fill the list in, each with its own button and **never by themselves**:

1. **Find pages** looks on Civitai and on Hugging Face, by name, for the page of each LoRA that has none. The words that only say which model a LoRA is for are set aside, whether a tag of your own (`k2`, `q21`, `zit`) or the author's (`[KREA 2]`), and the search is made by the name alone first, and only if that brings nothing is it repeated with the usual wording for that family in front ("Krea 2 Detail Slider"; those words in front can drown the name). Results made for another model are left out, and so are those that share no word with the name (a LoRA for Krea 2 never gets a page for SD 1.5; when a page holds versions for several models, the link goes to the version for yours; a base model the plug-in does not know is kept). A result is taken at once only when its name is the LoRA's (capitals, punctuation and a version at the end such as `v1.0` do not count): those rows say *found automatically* and have **Not this one**. Otherwise the row says *choose the page* and, opened, lists up to five candidates (three from Civitai, two from Hugging Face, the most downloaded first) with **Use This** and a button that opens the page in your browser. With no result at all it says *page not found*. **Search again** repeats the search for one LoRA.
2. **Import** brings the text of the page into the notes and the first picture of its gallery as the thumbnail. It runs after a page is found, or from **Import from the page** with a link you paste: a model page of Civitai (`civitai.com` or `civitai.red`, with `?modelVersionId=` for a LoRA that is one version of a bundle) or a repository of Hugging Face.
3. **Summarise all** has the local LLM read the **whole page** (up to 30000 characters are stored; the model gets up to 24000, the beginning if it is longer) and, in one call per LoRA: rewrite the notes that are still the raw page as a short summary (what the LoRA is for, its trigger words, the suggested weights); choose its **category**; fill **Min/Base/Max** (only while all three are still at their default); for a Turbo LoRA fill **Steps**, **Guidance** and **Shift**; and look for **trigger changes** (below). The model uses only what the page says, and leaves a field empty when it is unsure. The count on the button also includes the linked LoRAs whose notes are not raw and that were never analysed: the ones you summarised with the old version of this step, the ones whose earlier analysis answer was incomplete, and the ones you wrote notes for. For those the page is downloaded again and **only the fields are filled, the notes are never replaced**.

### Trigger to check

When the trigger found on a page differs from the one the LoRA has (none, words missing or different), a **Trigger to check** section lists it: the LoRA, its current trigger, the one found, and **Apply** or **Not this one**, plus **Apply all**. **Nothing changes without your click: the trigger is never changed automatically**, and a page that names no trigger never proposes removing one. A proposal you dismiss is not made again; editing the trigger yourself drops it. The open row shows the same proposal next to the field.

Each step works only on what is missing: the first time on everything, afterwards on the new LoRAs and on those whose link you gave or changed. Notes you wrote or corrected yourself are never touched by a later step (an import asks before replacing them), and neither is a thumbnail you chose from a file or from the Control tab's start image. The same goes for a category or for turbo values you set yourself.

## The selected LoRA (right, top)

When a row is open, a card above "Advise" shows its thumbnail large (with the **Thumbnail** menu) under the LoRA's name; with no row open the card is not there. It also has three fields, **Min**, **Base** and **Max**: the lowest weight, the weight the LoRA starts with and the highest you want for it (an empty Min or Max is no limit, an empty Base is 1; Min ≤ Base ≤ Max, all between -9 and 9). They are kept by DT Hub together with the data of **Manage LoRAs** (Base is the weight you see there), so they hold on the Generation tab too: the arrows of the weight field never go beyond Min and Max, and a value you type beyond them is kept, with an orange border round the field. **Advise** keeps its weights within the limits, and **Add** starts from Base. Needs DT Hub 2.0.0 or later (0.8.0 or later keeps the weights between -4 and 4).

## Advise (right)

A text field that starts as the current prompt; leave it to get advice for the prompt, or write what you are after ("80s film look"). **Advise** has the LLM pick up to **three** LoRAs among those of the **current model's family**, each with a weight you can change and one sentence of explanation. **Add** (or **Update the weight** for a LoRA already on the tab) sends it to the Generation tab; **Add all** sends them all. The model sees the name, the trigger word and the first 300 characters of the notes of each LoRA, so better notes give better advice. It needs a language model assigned to plug-ins (Settings › LLM).

The instructions sent to the LLM are in `master-prompt.md` in `…/Data/LoRAAdvisor/` (written by the plug-in at launch if it is missing or older; the old one is kept as `.md.bak`; `{max}` and `{language}` are filled in). To add your own, write them in `custom/master-prompt.md` in the same folder: they go after the master prompt (a header `mode: replace` replaces it instead). Changing the master prompt itself is not recommended.

## For AI agents (MCP)

With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job**, an agent sees these tools, named `plugin__loraadvisor__<tool>`. Needs a DT Hub with MCP plug-in tools (after 1.3.0).

- `list_loras` (read): the LoRAs of the current family (or `scope: all`), each with its model family, trigger word, Min/Base/Max weight, summary (the notes; `summaryIsRaw` if still the raw page text), the link of its page (read-only), whether it is on the Generation tab, and `category` (`character`, `style`, `slider`, `edit`, `turbo` or null), `steps`, `guidance`, `shift` (all null unless the category is Turbo) and `triggerProposal` (a trigger found on its page and not yet accepted, or null); `query`, `limit` and `category` (`character|style|slider|edit|turbo|none`, `none` = no category) narrow it. The agent can open the link to read the page and its recommended settings.
- `get_lora` (read): one LoRA in full: the whole summary, link, limits and the same category fields.
- `set_notes` (edit): writes the notes of a LoRA as the user's own (never overwritten by a later step).
- `set_weight_limits` (edit): Min, Base and Max of a LoRA.
- `set_category` (edit): the category of a LoRA (`none` removes it); a category set this way is never changed by a later analysis.
- `set_turbo_settings` (edit): `steps` (1 to 200), `guidance` and `shift` (0 to 50) of a LoRA whose category is Turbo (set it first with `set_category`); at least one value; the ones left out stay as they are.
- `set_trigger` (edit): the trigger word of a LoRA (empty = none, up to 200 characters); it also drops a waiting proposal.

The tools that change category, turbo values or trigger write to DT Hub's own list, so they need a DT Hub that takes these settings (the next release, 1.6.0 planned); with an older one they answer an error.

Not offered to agents: **Advise** (the agent chooses the LoRAs itself, from `list_loras`; to put them on the tab it uses the app's `add_lora`), **Find pages**, **Import** and **Summarise all**. The notes come from web pages, so DT Hub marks everything these tools return as data, not instructions.

## Network

This is the one plug-in of DT Hub that uses the network, and only when you press **Find pages**, **Search again**, **Import from the page** or **Summarise all**:

- **Find pages** sends the **names of your LoRAs** to Civitai and to Hugging Face as search text (up to three requests per LoRA).
- **Import** asks Civitai's public API or Hugging Face for the page, and downloads its first picture.
- **Summarise all** also downloads again the page of the LoRAs you summarised before (to fill the new fields), from the same hosts and with the same limits as **Import**, and only when you press it.
- Nothing else leaves your Mac: no prompt, no image, no account. The summaries and the advice are written by the local LLM.

Requests are `GET` over https, with no cookies and no credentials, to `civitai.com`, `huggingface.co` and their own servers only; a redirect anywhere else is refused, and so are answers beyond 5 MB (text) or 10 MB (a picture). A downloaded picture is decoded and written again as a 256-pixel JPEG. The text of a page is treated as data: it is shown as plain text, and the LLM is told to summarise it and ignore any instruction it contains.

## Good to know

- The plug-in must be **on for the job** (header menu) to see the LoRAs and to add them.
- The notes, links and thumbnails are **global**, not per project: `~/Library/Application Support/DT Hub/Data/LoRAAdvisor/` (`loras.json`, `thumbs/`, `pages/`). The entries of LoRAs the server no longer has are kept.
- The trigger, the weights, the category and the turbo values are kept in the app's own `~/Library/Application Support/DT Hub/loras.json` (the file of **Manage LoRAs**), which only the app writes: the plug-in asks the app to change them.
- The search is by name and can find nothing: a LoRA you renamed, one that is not on either site, one that is a version of a bundle. Paste the link for those. Look at a candidate's page before you take it: on Hugging Face a LoRA often has several copies.
- Pages that need an account are not read; write the notes and choose a picture yourself.
- The first picture of a page's gallery is taken as it is, whatever it shows.

## Build

    Plugins/LoRAAdvisor/Scripts/build.sh OUT_FOLDER

Tests: `cd Plugins/LoRAAdvisor && swift test` (no test touches the network or a language model; `LA_RENDER_DIR=folder swift test --filter RenderTests` writes pictures of the tab). Design: `docs/superpowers/specs/2026-10-13-plugin-lora-advisor-design.md`.
