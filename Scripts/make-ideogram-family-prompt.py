#!/usr/bin/env python3
"""Genera Packages/Sources/HubCore/Prompts/IdeogramFamilyPrompt.swift: il Family prompt di Ideogram 4 e 4.6.

Scarica i due prompt di sistema ufficiali del magic prompt (ideogram-oss/ideogram4.6, Apache-2.0,
src/ideogram4/magic_prompt_system_prompts/text_to_image_v1.txt e image_to_image_v1.txt), ne prende la sezione [SYSTEM]
senza cambiare una parola e li mette dentro il testo di DT Hub: quando usare l'uno o l'altro e le poche regole che DT Hub
aggiunge (rapporto d'aspetto, niente bbox). Il testo e' inviato solo agli LLM raggiunti da un server (header `llm: server`):
in locale c'e' la LoRA.
Uso: python3 Scripts/make-ideogram-family-prompt.py            (scarica)
     python3 Scripts/make-ideogram-family-prompt.py <t2i.txt> <i2i.txt>   (da file)
"""
import pathlib, re, sys, urllib.request

root = pathlib.Path(__file__).resolve().parent.parent
base = "https://raw.githubusercontent.com/ideogram-oss/ideogram4.6/main/src/ideogram4/magic_prompt_system_prompts/"


def read(name, local):
    if local:
        return pathlib.Path(local).read_text()
    with urllib.request.urlopen(base + name, timeout=30) as response:
        return response.read().decode("utf-8")


def system(text):
    match = re.search(r"\[SYSTEM\]\n(.*?)(?:\n\[USER\]|\Z)", text, re.S)
    if not match:
        sys.exit("sezione [SYSTEM] non trovata")
    return match.group(1).strip("\n")


local = sys.argv[1:3] if len(sys.argv) == 3 else [None, None]
t2i = system(read("text_to_image_v1.txt", local[0]))
i2i = system(read("image_to_image_v1.txt", local[1]))
for part in (t2i, i2i):
    if '"""#' in part or "\\#(" in part:
        sys.exit("il testo rompe la stringa raw di Swift")

intro = """The final prompt is the JSON caption that Ideogram 4 and Ideogram 4.6 were trained on. Reply with ONE JSON object only, minified on a single line: no markdown fence, no title, no explanation, no comments, no alternatives. This is Ideogram's own magic prompt (Apache-2.0, github.com/ideogram-oss/ideogram4.6), here in two parts, with a few rules from DT Hub.

Model notes:
HOW TO CHOOSE THE PART. Choose it first, then follow only that part and ignore the other.
- PART A (text-to-image): the request is a text idea after "User idea:", with no attached images, or it asks you to describe one picture as a prompt (then the picture is the idea: caption what it shows, as a new text-to-image caption). Output the three-key caption of PART A.
- PART B (image-to-image, an edit): the request lists "Attached images" (or "REFERENCE IMAGE ASPECT RATIOS") and the prompt asks for a change to them or uses them as references ("image 1", "image 2"). Output {"target_canvas":...,"instruction_caption":...} of PART B. Never mix the two shapes.

DT HUB RULES. They come first when they disagree with a part.
- Aspect ratio. PART A: the request has a line "TARGET IMAGE ASPECT RATIO: W:H (width:height)." Echo that W:H in `aspect_ratio`; with no such line follow the `auto` rule of PART A. PART B: the request lists the ratio of each reference ("REFERENCE IMAGE ASPECT RATIOS"); copy a listed ratio exactly as PART B says, and number the images as the request numbers them.
- No bounding boxes anywhere, in either part: leave out every `bbox` field. This replaces the BBOX STRATEGY section of PART A. Say where things are in words, as the descs already do.
- The request may end with "Extra instructions": a change the user asks on top of the idea or of the edit (for example "change her dress to medieval armour"). Apply it to the caption as part of the idea, so that the elements and the descriptions show it; it wins over the rest of the request where they disagree.
- Any negative prompt in the request is not part of the caption: ignore it.
- The idea and the quoted text may be in any language. Everything you write stays in English, except the characters of a `text` field, which follow the user's language and script (as PART A says).

=== PART A: TEXT-TO-IMAGE (text_to_image_v1) ===

""" + t2i + """

=== PART B: IMAGE-TO-IMAGE (image_to_image_v1) ===

""" + i2i + "\n"


def entry(label):
    return f"""---
label: {label}
llm: server
maxWords: 900
negative: false
version: 2
words: 200-600
---
{intro}"""


out = f"""// Generato da Scripts/make-ideogram-family-prompt.py. Il testo dei due prompt e' quello ufficiale di Ideogram
// (ideogram-oss/ideogram4.6, Apache-2.0: src/ideogram4/magic_prompt_system_prompts/text_to_image_v1.txt e image_to_image_v1.txt),
// con in testa le istruzioni di DT Hub. Va solo agli LLM raggiunti da un server (header `llm: server`).

extension EmbeddedPrompts {{
  static let ideogram4 = #\"\"\"
{entry("Ideogram 4")}\"\"\"#

  static let ideogram4_6 = #\"\"\"
{entry("Ideogram 4.6")}\"\"\"#
}}
"""
(root / "Packages/Sources/HubCore/Prompts/IdeogramFamilyPrompt.swift").write_text(out)
print("ok", len(t2i), len(i2i))
