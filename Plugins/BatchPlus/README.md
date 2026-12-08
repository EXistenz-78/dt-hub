# Batch plus

A plug-in for DT Hub that prepares a **series of consecutive RUNs** and sends it to the app as a pipeline: you press **Run** and get one image per pass. **Works with: all model families.**

<p align="center">
  <img src="../../docs/images/batch-plus.png" alt="Batch plus: list of prompts" width="24%">
  <img src="../../docs/images/batch-plus-parameters.png" alt="Batch plus: parameters" width="24%">
  <img src="../../docs/images/batch-plus-wildcards.png" alt="Batch plus: wildcard prompts" width="24%">
  <img src="../../docs/images/batch-plus-samplers.png" alt="Batch plus: sampler list" width="24%">
</p>

Two modes, one at a time:

- **Parameters.** The parameters of the Generation tab are shown read-only, each number that can vary with an **Increment** box. The number of passes is 2–50; pass *k* uses *value + (k − 1) × increment*, and several increments vary **together**. Pass 1 uses the current values. Steps 10 (+10) and guidance 3 (+2) over 3 passes give (10, 3), (20, 5), (30, 7).
  Varying parameters: **steps, guidance, shift, CFG-Zero\* initial steps, seed and the weight of each LoRA**. The **sampler** varies too, with a menu of the 20 samplers: tick them in the order you want, at most one per pass (pass 1 uses the first, and so on; later passes keep the tab's sampler). The others (model, size, switches, batch, advanced values, extras) are shown without an increment.
  Each pass can also have its own **scheduler** (a menu like the sampler's, one per pass in the order ticked; later passes keep the tab's) and its own **LoRAs**: under *LoRAs of each pass* every pass has a **+** that opens the searchable list of the model's LoRAs, as many per pass as wanted, each with its weight; the trigger word goes in by itself. An **All passes** row comes first: its LoRAs go to every pass, and only there each has an **increment** of its weight (pass *k* uses *weight + (k − 1) × increment*, within the LoRA's limits and -9 to 9; weights beyond -4 to 4 need DT Hub 2.0.0 or later); a pass's own choice of the same LoRA wins. A LoRA for all passes without an increment does not make a series by itself. All of them are **added** to those of the Generation tab, which stay in every pass; a LoRA already on the tab gets the pass's weight there, also over an increment. A choice the model cannot take (another family, a file that is gone) stays in the list, marked, and is not sent; so do the choices of passes beyond the current number. Only DT Hub's own server follows a scheduler, and the Substep samplers ignore it: the tab says so. The scheduler needs DT Hub 2.0.0 or later.
- **Prompts.** One prompt written with **lists of terms**, one pass per term. A term sits between `<` or `|` and `>` or `|`: `<dog|cat|squirrel>` is a list of three terms. The text outside the lists is the same in every pass. How the lists meet is chosen with **Pairing**. **In order** (the default): pass *k* takes the *k*-th term of each list:
  `A photo of a <dog|cat|squirrel> that <runs|jumps|rolls> on a lawn` gives three prompts (dog, runs), (cat, jumps), (squirrel, rolls). Terms on separate lines with nothing between them are one list: `<text1>` newline `<text2>` newline `<text3>` gives three prompts. With lists of different lengths the passes are as many as the longest list, and a shorter one keeps its last term for the extra passes. A `>` outside a list and a `<` inside a term are plain text (no `><`). **Shuffle** uses each list in a random order of its own (the preview shows the order that will be sent; the dice button shuffles again, and every send draws a new order); with a shorter list, it goes on in a fresh random order. **All combinations** makes one pass for every way of taking a term from each list, the last list changing fastest: `<A1|A2|A3> in a <B1|B2|B3>` gives nine prompts (A1 B1, A1 B2, A1 B3, A2 B1 …). They multiply fast: the tab warns from 20 passes and does not send more than 1000.

Details:

- The increment accepts a comma or a point and a sign (`-0,5`); empty or `0` means "does not vary". Steps, initial steps and seed need whole numbers. A red border marks a box that is not valid.
- **Fixed seed** (on by default): every pass uses the current seed with the random seed switched off; with an increment on the seed, the seed grows by that amount (never random). It also applies to Prompts mode, so the results are comparable.
- With "Shift: auto" on, Draw Things ignores the shift and its increment box is disabled.
- The **preview** lists the values of each pass, as computed; the app brings values outside the allowed range back into it.
- A pass changes only what it lists: **never a size, never a preset**; the advanced values and the extras are those of the tab. This uses the `fields` and `loras` of a pipeline step (`PluginKit/README.md`) and needs a DT Hub that sends the tab's `parameters` in the context; otherwise the Parameters mode says so and Prompts mode still works.
- The state (mode, increments, passes, fixed seed, prompts) is kept **per project**.

## For AI agents (MCP)

Since **1.2**. With DT Hub's remote control on (Settings › Remote control) and the plug-in **on for the job**, an agent sees these tools, named `plugin__batchplus__<tool>`, for every model family. Needs a DT Hub with MCP plug-in tools that can run a plug-in's pipeline (after 1.3.1; the run of a static list of passes needs the version that follows).

- `get_status` (read): the mode, passes, increments, samplers, switches, the values of the Generation tab the series starts from (with its LoRAs), the schedulers and the LoRAs chosen, the LoRAs that can be chosen, the preview of every pass (or the prompts the text makes), the number of RUNs, and why the series cannot go (`blocker`).
- `set_batch` (edit, «Modify the tab» or more): defines the series on the tab **without generating** and answers the preview, so the agent can judge it first. Arguments (all optional; what you leave out stays): `mode` (`parameters` or `prompts`), `passes` (2–50), `steps_increment`, `guidance_increment`, `shift_increment`, `cfg_zero_steps_increment`, `seed_increment`, `lora_file` + `lora_increment`, `samplers` (comma-separated sampler numbers, listed by `get_status`), `schedulers` (the same, from 0, the sampler's own, to 7), `pass_loras` (a JSON text such as `[{"pass":2,"file":"x.ckpt","weight":0.8}]` that replaces every choice; `[]` removes them), `all_loras` (the same for every pass, `[{"file":"x.ckpt","weight":0.4,"increment":0.2}]`), `fixed_seed`, `prompt_text`, `pairing` (`in_order`, `shuffle` or `combinations`), `shuffle` and `reset`. `0` clears an increment. Everything is checked before anything changes.
- `start_batch` (generate, «Full control» only): does what `set_batch` does with the same arguments (none: what it defined) and then presses RUN. It returns a `job_id` at once; the agent follows it with `wait_for_job`, stops it with `stop` and reads the pictures with `get_results` / `get_image`.

**Budget and consent.** Starting goes through the same path as the app's `run_pipeline`: one job at a time, **every pass is a RUN and counts as images against the session budget** (the batch count and size of the tab multiply it), and a series over the user's confirmation threshold waits for the user's yes in DT Hub. From 20 passes (where the tab shows its warning) `start_batch` refuses unless the call carries `confirm_long: true`: the agent must ask the user first. A series never changes a size or a preset, as in the tab.

The prompts and the file names in the answers come from the project and from the agent's own earlier calls: DT Hub marks them to the agent as data, not instructions.

Build: `Plugins/BatchPlus/Scripts/build.sh <folder>` → `BatchPlus.dthubplugin`. Tests: `swift test` in this folder. Design: `docs/superpowers/specs/2026-10-09-plugin-batch-plus-design.md`.
