# BioCore

**Try it live:** [nirwan1265.github.io/BioCore](https://nirwan1265.github.io/BioCore) (the app on Posit Connect Cloud; the first visit can take a minute to wake up). The analysis goal is read by the [Biodes intent model](https://huggingface.co/spaces/nirwan1265/biodes-intent).


<p align="center"><img src="bio_suite.svg" alt="Biodes, Simitall, Bioana and Biopaint around a shared study folder" width="860"></p>

<p align="center"><b>Describe an experiment in plain English. Biodes designs it, Simitall simulates data for it, Bioana analyses the data and checks what it recovered.</b></p>

<p align="center"><img src="docs/app_steps.png" alt="The app: design, simulate, analyze" width="100%"></p>

**Building or changing it?** [WORKFLOW.md](WORKFLOW.md) is the map of the whole system, and
[advisor/README.md](advisor/README.md#runbook-papers-to-a-live-advisor) has the commands, step 01 to 13.

## Try it

```r
# install the three tools once
install.packages(c("remotes", "shiny", "bslib", "DT", "ggplot2", "zip"))
remotes::install_github(c("nirwan1265/BioDesignGPT", "nirwan1265/simitall", "nirwan1265/Bioana"))

# run the app straight from GitHub
shiny::runGitHub("BioCore", "nirwan1265", subdir = "app")
```

Type an experiment in the box in the middle of the page (or pick one from **Start from an example...** above it) and press **Design it** or Enter. Then use **Next: simulate data** and **Next: analyze it** at the bottom of each page. The study folder downloads from the top bar.
Anything the text does not say (for example the number of replicates) is filled with a stated default and listed
on the page. **Download the study folder** gives the design, randomized layout, sample sheet, simulated data, the
planted truth and Bioana's results in one zip.

| Tool | Does | Repository |
|---|---|---|
| Advisor | what published studies did (study cards from about 54,000 open-access papers), routes and a design draft for Biodes | this repository: `advisor/`, `advisor_space/` |
| Biodes | plain English → design, layout, model, analysis goal | [BioDesignGPT](https://github.com/nirwan1265/BioDesignGPT) |
| Simitall | design → data with known effects | [simitall](https://github.com/nirwan1265/simitall) |
| Bioana | data → analysis with published packages, scored against the truth | [Bioana](https://github.com/nirwan1265/Bioana) |
| Biopaint | figures (in progress) | |

## How the app works

```
Your experiment (text) --> Biodes  (studyforge_ask: intent model + rules -> StudySpec; fill_layout_defaults;
                                    layout_from_spec; write_design_package -> study folder)
                       --> Simitall (simitall_from_biodes: data with planted effects, sim_truth.json)
                       --> Bioana   (bioana_analyze: fits the design's model, scores what it recovered)
```

Everything runs in R on the server; the study folder (`study_spec.json`, `field_layout.csv`,
`sample_metadata_template.tsv`, simulated data, `sim_truth.json`, Bioana results) is the hand-off between the tools
and can be downloaded as a zip.

**1 Design** (`app/app.R` design_ui, `app/R/editor.R`)
- A grey line says whether the intent model read the question and what it read (goal, factors, response).
- The design in one sentence (`design_sentence()`), then the model formula.
- When a word can be read two ways (part of what is measured, or a factor that is varied) both readings are shown
  and one click switches (`readings_ui`; Biodes keeps them in `analysis.readings`).
- Biodes's questions, each with an answer box. "Add my answers and redesign" appends the answers to the experiment
  text and designs again, so the answers are read like the rest of the text.
- "Change the plan": every value Biodes used (factors and levels, goal, experimental unit, replicates, design,
  outcome and type, expected proportions, smallest difference, SD, significance level, power), each with a short
  explanation, its typical range and a chip for its source (your text, intent model, power calculation, Biodes
  default, you set it). Changes are passed back as fixes (`studyforge_ask(fix = ...)`, `collect_fix()`), which win
  over the text and the defaults.
- The randomized layout, the sample sheet, and tabs for the replicate simulation (Simitall power sweep), setup risks
  and Biodes's full output.

**2 Simulate** (`app/R/sim_editor.R`)
- What was simulated in one sentence; the planted effects as a table; the simulated data plot.
- "Change the simulation": treatment effect, interaction, noise SD, baseline mean, attrition, and every setting of
  the omics simulators (plain-English name, technical name, unit, typical range, the question to ask yourself).
  Values go to `simitall_from_biodes(effect =, residual_sd =, interaction_effect =, params =)` or into
  `study_spec.json` (baseline mean, attrition), then the data are simulated again.

**3 Analyze**: what Bioana recovered against the planted truth, per data set, with every analysis choice and its
source. (Not yet redesigned like the first two pages.)

**Limits**: the app is as good as Biodes's reading of the text. The intent model reads the goal, the goal factors
and the response; everything else comes from word rules, which miss new wordings (see "Current state" in the
[Biodes README](https://github.com/nirwan1265/BioDesignGPT#current-state-read-this-first-2026-11-30)). Breeding
schemes (selfing generations, crossing plans) are not designed yet.

| file | what it does |
|---|---|
| `app/app.R` | UI, theme, the three steps, run_design / do_simulate / do_analyze |
| `app/R/editor.R` | the editable design plan, source chips, design sentence, fixes |
| `app/R/sim_editor.R` | the editable simulation, planted-effects table, re-simulation |
| `app/R/teach.R`, `app/R/helpers.R` | tables and plots (layout, data sets, QC, recovery, parameters) |
| `app/manifest.json` | packages and pinned commits for Posit Connect Cloud |
| `intent_space/` | the Hugging Face Space serving the intent model (Gradio, ZeroGPU) |
| `docs/index.html` | the short link nirwan1265.github.io/BioCore, forwarding to the live app |

## The intent model (Hugging Face Space, free ZeroGPU)

Biodes asks the Biodes intent model what the question asks for (the analysis goal and its factors); the Plan &
parameters tab shows what the model read and from which words. The model runs on a free Gradio Space with
ZeroGPU (`intent_space/`; Docker Spaces are paid): it answers `question -> JSON` at
`https://nirwan1265-biodes-intent.hf.space` (API name `read_intent`), and the app calls it.

Create it on huggingface.co (New Space, name `biodes-intent`, SDK Gradio, blank template, ZeroGPU), then:

```bash
hf upload nirwan1265/biodes-intent intent_space . --repo-type space
```

The Space serves `nirwan1265/biodes-intent-1.5b-r3` (Space variable `MODEL_REPO`); a new model version: change that variable and restart it.

Run the model locally instead (Mac): `brew install llama.cpp`, download the `.gguf` and `prompt.json` from the
model repo, `llama-server -m <file>.gguf -c 4096 --port 8080`, then in R
`Sys.setenv(BIODES_INTENT_URL = "http://127.0.0.1:8080", BIODES_INTENT_PROMPT = "prompt.json")`.

## Deploy (Posit Connect Cloud, free)

1. Sign in at [connect.posit.cloud](https://connect.posit.cloud) with GitHub.
2. **Publish** → **Shiny** → repository `nirwan1265/BioCore`, branch `main`, primary file `app/app.R`.
3. Connect Cloud installs the packages listed in `app/manifest.json` (including the three tools at the commits named there).
4. In the app's settings, add the variable `BIODES_INTENT_URL` = `https://nirwan1265-biodes-intent.hf.space`
   (and the secret `HF_TOKEN`, a Hugging Face read token, so the requests use your ZeroGPU quota). Without it the
   app uses the rules.

After the tools change, refresh the manifest from R in the repository root and push:

```r
remotes::install_github(c("nirwan1265/BioDesignGPT", "nirwan1265/simitall", "nirwan1265/Bioana"))
rsconnect::writeManifest("app")
```
