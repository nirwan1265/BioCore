# BioCore

<p align="center"><img src="bio_suite.svg" alt="Biodes, Simitall, Bioana and Biopaint around a shared study folder" width="860"></p>

<p align="center"><b>Describe an experiment in plain English. Biodes designs it, Simitall simulates data for it, Bioana analyses the data and checks what it recovered.</b></p>

<p align="center"><img src="docs/app_steps.png" alt="The app: design, simulate, analyze" width="100%"></p>

## Try it

```r
# install the three tools once
install.packages(c("remotes", "shiny", "bslib", "DT", "ggplot2", "zip"))
remotes::install_github(c("nirwan1265/BioDesignGPT", "nirwan1265/simitall", "nirwan1265/Bioana"))

# run the app straight from GitHub
shiny::runGitHub("BioCore", "nirwan1265", subdir = "app")
```

Type an experiment (or pick an example), then press **1. Design it**, **2. Simulate data**, **3. Analyze**.
Anything the text does not say (for example the number of replicates) is filled with a stated default and listed
on the page. **Download the study folder** gives the design, randomized layout, sample sheet, simulated data, the
planted truth and Bioana's results in one zip.

| Tool | Does | Repository |
|---|---|---|
| Biodes | plain English → design, layout, model, analysis goal | [BioDesignGPT](https://github.com/nirwan1265/BioDesignGPT) |
| Simitall | design → data with known effects | [simitall](https://github.com/nirwan1265/simitall) |
| Bioana | data → analysis with published packages, scored against the truth | [Bioana](https://github.com/nirwan1265/Bioana) |
| Biopaint | figures (in progress) | |

## Deploy (Posit Connect Cloud, free)

1. Sign in at [connect.posit.cloud](https://connect.posit.cloud) with GitHub.
2. **Publish** → **Shiny** → repository `nirwan1265/BioCore`, branch `main`, primary file `app/app.R`.
3. Connect Cloud installs the packages listed in `app/manifest.json` (including the three tools at the commits named there).

After the tools change, refresh the manifest from R in the repository root and push:

```r
remotes::install_github(c("nirwan1265/BioDesignGPT", "nirwan1265/simitall", "nirwan1265/Bioana"))
rsconnect::writeManifest("app")
```
