# BioCore: describe an experiment in plain English; Biodes designs it, Simitall simulates data for it,
# Bioana analyses the data and checks it against what Simitall planted.
library(shiny)
library(bslib)
library(studyforge)   # Biodes  (github.com/nirwan1265/BioDesignGPT)
library(simitall)     # Simitall (github.com/nirwan1265/simitall)
library(bioana)       # Bioana  (github.com/nirwan1265/Bioana)
library(ggplot2)
library(DT)
# analysis engines Bioana calls when they are installed (listed so a deployment installs them)
if (FALSE) { library(lme4); library(lmerTest); library(emmeans); library(survival); library(coxme); library(limma); library(edgeR)
  library(rrBLUP); library(edgeR); library(limma); library(DESeq2); library(pwr); library(agricolae); library(zip) }

examples <- c(
  "Field trial: hybrids x nitrogen x irrigation (split plot)" =
    "Field trial of 24 sorghum hybrids under two nitrogen rates (0 and 120 kg N/ha) and two irrigation regimes (full and deficit) at 3 locations over 2 seasons with 3 replicates; irrigation can only be applied to whole main plots; we measure grain yield and want to know whether the nitrogen response differs between hybrids.",
  "RNA-seq: genotype x drought" =
    "RNA-seq of leaves from wild type and mutant Arabidopsis under drought and well-watered conditions, 4 plants per genotype per treatment; we want genes whose drought response differs between genotypes.",
  "GWAS panel in an alpha lattice" =
    "GWAS of plant height in 300 sorghum accessions grown in an alpha lattice with 2 replicates at one location in one season.",
  "Germination (time to event)" =
    "Seeds of 2 sorghum lines primed or not in 12 trays in a growth chamber, 10 seeds per treatment per tray, days to germination checked every 2 days, followed for 21 days; seed rot can occur before germination; the priming effect is delayed; hazard ratio 0.6.",
  "Mice: diet, adjusted for sex and baseline (ANCOVA)" =
    "Mice on two diets, 12 per group, final body weight adjusting for sex and baseline body weight.",
  "ChIP-seq, short prompt (Biodes fills the rest)" =
    "arabidopsis greenhouse nitrogen experiment for chipseq",
  "Short prompt (Biodes fills the rest with defaults)" =
    "rnaseq arabidopsis in low nitrogen experiment. design it.")

# ---- look: light slate and blues (dark slate #1F1F20, steel blue #2B4C7E, light blue #567EBB, soft gray #DCE0E6),
# Times New Roman; one centred column, the question box at the centre of the page ----
pal <- list(bg = "#eef0f3", surface = "#ffffff", raised = "#DCE0E6", line = "#c4cbd5",
            fg = "#1F1F20", muted = "#535d6b", leaf = "#2B4C7E", amber = "#8a5a00", sky = "#567EBB")
theme <- bs_theme(version = 5, bg = pal$bg, fg = pal$fg, primary = pal$leaf, secondary = pal$muted, warning = pal$sky,
                  "font-size-base" = "1.0625rem", "border-color" = pal$line, "card-bg" = pal$surface,
                  "input-bg" = pal$raised, "input-border-color" = pal$line, "link-color" = pal$leaf,
                  base_font = font_collection("Times New Roman", "Times", "Liberation Serif", "serif"),
                  heading_font = font_collection("Times New Roman", "Times", "Liberation Serif", "serif"))
css_vars <- paste0(":root { ", paste0("--", names(pal), ":", unlist(pal), ";", collapse = " "), " }")
css <- paste0(css_vars, "
body { background: var(--bg); }
.text-muted, .form-text { color: var(--muted) !important; }
.navbar { background: var(--bg) !important; border-bottom: 1px solid var(--line); }
.navbar-brand { font-weight: 700; letter-spacing: .01em; }
.zip-item { display: flex; align-items: center; height: 100%; }
.zip-item .btn { border-radius: 999px; padding: .25rem .9rem; }
.report-link { color: var(--amber); font-weight: 600; font-size: .95rem; margin-right: .4rem; text-decoration: none; }
.report-link:hover { text-decoration: underline; color: var(--amber); }
.navbar .nav-link { font-weight: 600; color: var(--muted); }
.navbar .nav-link.active, .navbar .nav-link:hover { color: var(--fg); }
.navbar .nav-link.active { box-shadow: inset 0 -2px 0 var(--leaf); }
.page-col { max-width: 1180px; margin: 0 auto; padding: 0 1.25rem 3rem; }
/* the question box */
.hero { max-width: 820px; margin: 9vh auto 1.6rem; }
.hero h1 { font-size: clamp(2.2rem, 4vw, 3.1rem); font-weight: 700; line-height: 1.05; margin: 0 0 .7rem; }
.hero p { color: var(--muted); font-size: 1.15rem; line-height: 1.5; max-width: 62ch; margin: 0; }
.composer { max-width: 820px; margin: 0 auto 2rem; }
.composer.top { margin-top: 1.5rem; }
.composer-opts { display: flex; flex-wrap: wrap; align-items: center; gap: .35rem 1rem; padding: .45rem .9rem;
  background: var(--raised); border: 1px solid var(--line); border-bottom: none; border-radius: 16px 16px 0 0; font-size: .95rem; }
.composer-opts .shiny-input-container { margin: 0; width: auto !important; }
.composer-opts .form-select, .composer-opts .form-control { padding: .2rem .6rem; font-size: .95rem; min-height: 0; background-color: var(--surface); }
.composer-opts #ex { width: 320px; max-width: 70vw; color: var(--fg); }
.composer-opts #seed { width: 6.5rem; }
.composer-opts .form-check { margin: 0; }
.composer-opts label { margin: 0; color: var(--muted); }
.composer-opts .opt { display: flex; align-items: center; gap: .45rem; }
.composer-opts .reader-more { font-size: .85rem; color: var(--muted); }
.composer-opts .reader-note { font-size: .8rem; color: var(--muted); max-width: 30rem; }
.composer-box { position: relative; background: var(--surface); border: 1px solid var(--line); border-radius: 0 0 16px 16px; }
.composer-box:focus-within { border-color: var(--leaf); }
.composer-box .shiny-input-container { margin: 0; width: 100% !important; }
.composer-box textarea { background: transparent !important; border: none !important; box-shadow: none !important; resize: vertical;
  padding: 1rem 1.1rem 3.6rem; font-size: 1.1rem; line-height: 1.5; color: var(--fg); min-height: 8.5rem; }
.composer-box textarea::placeholder { color: var(--muted); opacity: .8; }
.composer-send { position: absolute; right: .7rem; bottom: .7rem; }
.composer-send .btn { border-radius: 999px; padding: .45rem 1.2rem; font-weight: 700; }
.composer-hint { color: var(--muted); font-size: .85rem; margin-top: .45rem; padding-left: .2rem; }
/* results */
.card { border-color: var(--line); }
.card-header { font-weight: 700; font-size: 1.05rem; background: var(--raised); color: var(--fg); border-color: var(--line); }
.intent-line { background: var(--surface); border-left: 3px solid var(--leaf); padding: .5rem .8rem; margin-bottom: .9rem; color: var(--muted); }
.design-sentence { font-size: 1.5rem; font-weight: 600; line-height: 1.3; max-width: 60ch; margin: .2rem 0 .4rem; }
.design-model { color: var(--muted); margin-bottom: 1.1rem; }
.design-model code { color: var(--leaf); }
.ask { border: 1px solid var(--amber); background: rgba(138,90,0,.05); border-radius: 12px; padding: 1rem 1.25rem; margin-bottom: 1.25rem; }
.ask h3 { font-size: 1.2rem; font-weight: 700; color: var(--amber); margin-bottom: .2rem; }
.ask .q { font-weight: 600; margin: .8rem 0 .25rem; max-width: 75ch; }
.ask.alt { border-color: var(--sky); background: rgba(86,126,187,.07); }
.ask.rep { border-color: var(--leaf); background: rgba(43,76,126,.05); }
.ask.rep h3 { color: var(--leaf); }
.rep-note { color: var(--muted); margin-bottom: .6rem; max-width: 75ch; }
.rep-q { font-weight: 600; margin: 1rem 0 .4rem; display: flex; align-items: baseline; gap: .55rem; }
.rep-num { display: inline-flex; align-items: center; justify-content: center; width: 1.5rem; height: 1.5rem; border-radius: 999px;
  background: var(--leaf); color: #ffffff; font-size: .85rem; font-weight: 700; flex: none; }
.rep-row { display: flex; flex-wrap: wrap; align-items: center; gap: .4rem .8rem; }
.rep-row .shiny-input-container { margin-bottom: 0; }
.rep-inline { color: var(--muted); }
.ask.rep .radio label, .ask.rep .form-check-label { color: var(--fg); }
.ask.rep .shiny-input-radiogroup { width: 100% !important; max-width: 75ch; }
.rep-explain { margin-top: 1.1rem; padding: .9rem 1.1rem; border-left: 3px solid var(--leaf); background: var(--surface); border-radius: 0 10px 10px 0; max-width: 85ch; }
.rep-explain p { margin: .35rem 0; line-height: 1.5; }
.rep-n { font-size: 1.35rem; font-weight: 700; color: var(--leaf); margin-bottom: .3rem; }
.rep-unit { font-size: 1rem; font-weight: 400; color: var(--muted); margin-left: .5rem; }
.rep-warn { color: var(--amber); }
.kind-row { display: flex; flex-wrap: wrap; align-items: baseline; gap: .3rem .9rem; margin: .2rem 0 1rem; padding: .5rem .8rem;
  background: var(--surface); border: 1px solid var(--line); border-radius: 10px; }
.kind-row .shiny-input-container { margin: 0; width: auto !important; }
.kind-label { font-weight: 700; color: var(--muted); }
.kind-hint { flex-basis: 100%; color: var(--amber); font-size: .95rem; }
.nav-underline { margin: .4rem 0 1rem; gap: 1.4rem; border-bottom: 1px solid var(--line); }
.nav-underline .nav-link { color: var(--muted); font-weight: 700; font-size: 1.05rem; padding: .5rem 0; }
.nav-underline .nav-link.active { color: var(--fg); border-bottom-color: var(--leaf); }
.tab-content > .tab-pane > .ask, .tab-content > .tab-pane > .card { margin-top: .25rem; }
.ask.pop { border-color: var(--sky); background: rgba(86,126,187,.06); }
.ask.pop h3 { color: var(--sky); }
.ask.alt h3 { color: var(--sky); }
.alert-warning { background: rgba(138,90,0,.07); border-color: var(--amber); color: var(--fg); }
.alert-success { background: rgba(43,76,126,.08); border-color: var(--leaf); color: var(--fg); }
.prow { display: grid; grid-template-columns: minmax(170px, 1.15fr) minmax(170px, 1fr) minmax(170px, 1fr);
        gap: .5rem 1.25rem; padding: .7rem 0; border-bottom: 1px solid var(--line); align-items: start; }
.prow .form-group, .prow .shiny-input-container { margin-bottom: 0; }
.prow-name { font-weight: 700; }
.prow-why, .prow-range { font-size: .9rem; color: var(--muted); line-height: 1.35; }
.prow-range { margin-top: .35rem; }
.group-h { font-size: 1.1rem; font-weight: 700; color: var(--leaf); margin: 1.3rem 0 .2rem; }
.src-chip { display: inline-block; font-size: .8rem; font-weight: 700; padding: .12rem .55rem; border-radius: 999px; }
.src.text { background: rgba(43,76,126,.12); color: #2B4C7E; } .src.model { background: rgba(86,126,187,.16); color: #2d568f; }
.src.default, .src.simdefault { background: rgba(138,90,0,.12); color: #7a5000; } .src.power { background: rgba(95,70,150,.12); color: #4f3a85; }
.src.published { background: var(--sky); color: #ffffff; } .src.you { background: var(--leaf); color: #ffffff; }
.src.unset { background: rgba(83,93,107,.12); color: var(--muted); }
.legend-chips .src-chip { margin-right: .35rem; }
.nav-pills .nav-link { color: var(--muted); font-weight: 600; } .nav-pills .nav-link.active { background: var(--raised); color: var(--fg); }
table.dataTable { font-size: .95rem; }
pre, .shiny-text-output { background: var(--surface); color: var(--fg); border-color: var(--line); }
.empty-step { max-width: 820px; margin: 12vh auto; color: var(--muted); font-size: 1.15rem; }
/* the routes again on the simulate step */
.sim-routes { display: flex; flex-wrap: wrap; gap: .8rem; }
.sim-route { flex: 1 1 240px; padding: .7rem .9rem; border: 1px solid var(--line); border-radius: 10px; background: var(--surface); }
.sim-route.here { border-color: var(--leaf); border-width: 2px; background: var(--raised); }
.sim-route-name { font-weight: 700; }
.sim-route-steps { font-size: .85rem; color: var(--muted); padding-left: 1.1rem; margin: .2rem 0 .5rem; }
.route-programme { border-left: 3px solid var(--sky); background: var(--surface); padding: .6rem .9rem; margin-bottom: .75rem; font-size: .9rem; }
.route-programme.alts { border-left-color: var(--amber); }
.route-programme :last-child { margin-bottom: 0; }
.sim-route-shape { font-size: .85rem; margin: .2rem 0 .5rem; }
.sim-route-shape dt { color: var(--muted); font-weight: 400; }
.sim-route-shape dd { color: var(--fg); margin: 0 0 .3rem; }
.badge-here { font-size: .8rem; font-weight: 700; color: var(--leaf); }
/* literature advisor: one tab per route */
.advisor-intro { color: var(--muted); }
.advisor-overview { background: var(--surface); border-left: 3px solid var(--leaf); padding: .5rem .9rem; margin-bottom: .8rem; }
.advisor-overview p { margin: .3rem 0; }
.advisor-overview h2 { font-size: 1.3rem; font-weight: 700; margin: .2rem 0 .3rem; }
.btn-warning, .btn-warning:hover { color: #ffffff; }
.advisor-answer .card-header { background: var(--raised); }
.advisor-answer .nav-link { color: var(--muted); font-weight: 700; }
.advisor-answer .nav-link.active { color: var(--leaf); }
.route-pane { padding: .4rem .2rem; }
.route-pane h4 { font-size: 1.1rem; font-weight: 700; color: var(--leaf); margin: 1.2rem 0 .4rem; }
.route-go { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem 1rem; padding: .7rem .9rem; margin-bottom: 1rem;
  background: var(--raised); border-radius: 10px; }
.route-design { border-radius: 999px; font-weight: 700; padding: .4rem 1.2rem; }
@media (max-width: 900px) { .prow { grid-template-columns: 1fr; } .design-sentence { font-size: 1.25rem; } .hero { margin-top: 4vh; } }
@media (prefers-reduced-motion: no-preference) { .composer-box { transition: border-color .15s ease; } }
")
# Enter sends the question (Shift+Enter starts a new line)
js <- "
$(document).on('input', '#q', function() {
  var ex = $('#ex'); if (ex.val() && this.value !== ex.val()) ex.val('').trigger('change');
});
$(document).on('shiny:connected', function() {
  Shiny.addCustomMessageHandler('scroll_to', function(id) {
    setTimeout(function() { var el = document.getElementById(id); if (el) el.scrollIntoView({behavior: 'smooth', block: 'start'}); }, 300);
  });
});
$(document).on('keydown', '#q', function(e) {
  if (e.key === 'Enter' && !e.shiftKey && !e.isComposing) { e.preventDefault(); Shiny.setInputValue('q', this.value); $('#design').click(); }
});"
# plots follow the page colours
dark_plot <- function(p) {
  if (!inherits(p, "ggplot")) return(p)
  p + ggplot2::theme(text = ggplot2::element_text(colour = pal$fg, family = "serif"), axis.text = ggplot2::element_text(colour = pal$muted),
                     plot.background = ggplot2::element_rect(fill = pal$surface, colour = NA),
                     panel.background = ggplot2::element_rect(fill = pal$surface, colour = NA),
                     panel.grid = ggplot2::element_line(colour = pal$line), legend.background = ggplot2::element_rect(fill = pal$surface, colour = NA),
                     legend.key = ggplot2::element_rect(fill = pal$surface, colour = NA), strip.text = ggplot2::element_text(colour = pal$fg))
}

composer <- div(class = "composer",
  div(class = "composer-opts",
      div(class = "opt", selectInput("ex", NULL, choices = c("Start from an example..." = "", examples), width = "320px", selectize = FALSE)),
      div(class = "opt", checkboxInput("defaults", "Fill gaps with defaults", value = TRUE)),
      div(class = "opt", tags$label(`for` = "seed", "Seed"), numericInput("seed", NULL, 2026, min = 1, step = 1)),
      # who reads the question: the Biodes intent model (free, the default) or Google's Gemini (free tier, a key);
      # either answer goes through the same checks in Biodes. A bigger Biodes model is available from the author.
      div(class = "opt", selectInput("reader", NULL, width = "250px", selectize = FALSE, choices = c(
        "Reader: Biodes model (free)" = "biodes", "Reader: Google Gemini" = "gemini"))),
      div(class = "opt", tags$a(class = "reader-more", href = sprintf("mailto:%s?subject=BioCore%%20bigger%%20model",
        Sys.getenv("BIOCORE_REPORT_EMAIL", "tandukar.nirwan@gmail.com")), "Better reader (7B model): contact the author")),
      conditionalPanel("input.reader == 'gemini'", class = "opt reader-key",
        if (!nzchar(Sys.getenv("GEMINI_API_KEY"))) passwordInput("gemini_key", NULL, width = "260px",
          placeholder = "Your Gemini API key (aistudio.google.com)"),
        span(class = "reader-note", "Your question is sent to Google to be read."))),
  div(class = "composer-box",
      textAreaInput("q", NULL, value = "", rows = 4, width = "100%",
                    placeholder = "Ask any research question, e.g. RNA-seq of maize roots under low and high nitrogen, 4 plants per condition"),
      div(class = "composer-send", actionButton("design", "Design it", class = "btn-primary"))),
  div(class = "composer-hint", "Enter to design · Shift+Enter for a new line · published studies first, one route per tab, then design the one you want"))

ui <- page_navbar(
  title = "BioCore",
  id = "tabs",
  theme = theme,
  fillable = FALSE,
  header = tags$head(tags$style(HTML(css)), tags$script(HTML(js))),
  nav_panel("Design", value = "design",
            div(class = "page-col", uiOutput("hero"), composer, uiOutput("lit_ui"), uiOutput("lit_used"), uiOutput("design_ui"))),
  nav_panel("Simulate", value = "simulate", div(class = "page-col", uiOutput("sim_ui"))),
  nav_panel("Analyze", value = "analyze", div(class = "page-col", uiOutput("ana_ui"))),
  nav_panel("About", value = "about",
            div(class = "page-col",
                div(class = "hero", h1("How BioCore works"),
                    p(strong("Biodes"), " reads a plain-English description and turns it into a statistically defensible design: ",
                      "experimental unit, blocking, randomized layout, model and the analysis goal. ",
                      strong("Simitall"), " simulates data for that exact design with known effects. ",
                      strong("Bioana"), " analyses the data with published packages and scores how much of the planted truth it recovered. ",
                      "The ", strong("literature advisor"), " shows what published studies did for the question (about 54,000 ",
                      "open-access papers read into study records) and builds plans from them; the trial here uses Google Gemini, ",
                      "the full advisor (Qwen2.5-72B) is available from the author.")),
                tags$img(src = "bio_suite.svg", style = "max-width: 900px; width: 100%; display: block; margin: 0 auto; background: #f4f6f5; border-radius: 12px; padding: 1rem;"),
                p(class = "mt-4 text-center", "Source: ", a("Biodes", href = "https://github.com/nirwan1265/BioDesignGPT"), " · ",
                  a("Simitall", href = "https://github.com/nirwan1265/simitall"), " · ",
                  a("Bioana", href = "https://github.com/nirwan1265/Bioana"), " · ",
                  a("BioCore (this app)", href = "https://github.com/nirwan1265/BioCore")),
                p(class = "text-center text-muted small", "Everything runs in R on the server. The study folder holds the design, layout, ",
                  "metadata sheet, simulated data, the planted truth and Bioana's results."))),
  nav_spacer(),
  nav_item(uiOutput("report", class = "zip-item")),
  nav_item(div(class = "zip-item", downloadButton("zip", "Study folder (.zip)", class = "btn-outline-secondary btn-sm")))
)

server <- function(input, output, session) {
  rv <- reactiveValues(simn = 0, fix = list(), simfix = list(), a = NULL, spec = NULL, book = NULL, dir = NULL, err = NULL, sim = NULL, res = NULL, step = 0, sweep = NULL, sweep_err = NULL, kind = NULL)
  root <- file.path(tempdir(), paste0("biocore_", session$token))

  observeEvent(input$ex, if (nzchar(input$ex)) updateTextAreaInput(session, "q", value = input$ex))

  # the chosen reader, for this call only: Gemini sets BIODES_INTENT_URL = "gemini" and the key (the user's, kept in
  # this session only, else the server's GEMINI_API_KEY), then puts both back
  with_reader <- function(f) {
    rv$reader_msg <- NULL
    # what the reader said when it gave no answer (HTTP status and the service's own error text), shown on the page
    f0 <- f
    f <- function() withCallingHandlers(f0(), message = function(m) {
      x <- conditionMessage(m)
      if (grepl("did not answer|not the expected JSON|is not set", x)) rv$reader_msg <- trimws(x)
    })
    if (!identical(input$reader, "gemini")) return(f())
    keys <- c("BIODES_INTENT_URL", "GEMINI_API_KEY")
    old <- Sys.getenv(keys, unset = NA)
    on.exit(for (k in keys) if (is.na(old[[k]])) Sys.unsetenv(k) else do.call(Sys.setenv, stats::setNames(list(old[[k]]), k)))
    key <- if (nzchar(input$gemini_key %||% "")) input$gemini_key else Sys.getenv("GEMINI_API_KEY")
    if (!nzchar(key)) stop("Gemini needs an API key: paste yours (free at aistudio.google.com), or choose the Biodes reader.")
    Sys.setenv(BIODES_INTENT_URL = "gemini", GEMINI_API_KEY = key)
    f()
  }
  run_design <- function(use_defaults, q = input$q) {
    rv$err <- NULL; rv$book <- NULL; rv$sim <- NULL; rv$res <- NULL; rv$step <- 0; rv$sweep <- NULL; rv$sweep_err <- NULL
    rv$simfix <- list()
    withProgress(message = "Biodes is designing the study...", value = 0.3, {
      rv$reader_failed <- NULL
      a <- tryCatch(with_reader(function() studyforge_ask(q, fix = if (length(rv$fix)) rv$fix else NULL)), error = function(e) e)
      # Gemini gave no answer (bad key, quota, network): the Biodes model reads it instead, never the rules alone
      if (identical(input$reader, "gemini") && (inherits(a, "error") || is.null(a$spec$analysis$intent))) {
        rv$reader_failed <- if (inherits(a, "error")) conditionMessage(a) else rv$reader_msg %||% "no answer"
        a <- tryCatch(studyforge_ask(q, fix = if (length(rv$fix)) rv$fix else NULL), error = function(e) e)
      }
      if (inherits(a, "error")) { rv$err <- conditionMessage(a); return() }
      rv$a <- a
      s <- fill_layout_defaults(a$spec, reps = isTRUE(use_defaults), practice = a$practice)
      rv$spec <- s
      book <- tryCatch(layout_from_spec(s, seed = input$seed), error = function(e) e)
      if (inherits(book, "error")) { rv$err <- conditionMessage(book); return() }
      d <- file.path(root, "study"); unlink(d, recursive = TRUE); dir.create(d, recursive = TRUE)
      write_design_package(book, s, d)
      # the final plan (goals and model filled in) is what the page shows and edits
      rv$spec <- read_json_list(file.path(d, "study_spec.json")) %||% s
      rv$book <- book; rv$dir <- d; rv$step <- 1
      r0 <- as.integer(s$design$reps %||% 3)
      updateTextInput(session, "sweep_reps", value = paste(sort(unique(pmax(2L, c(2L, r0, r0 + 2L, 2L * r0)))), collapse = ", "))
    })
  }
  # the literature advisor: the user's Gemini key (advisor panel, reader field, or the server's own), never stored
  lit_key <- function() {
    for (k in list(input$lit_key, input$gemini_key, Sys.getenv("GEMINI_API_KEY"))) if (nzchar(k %||% "")) return(k)
    ""
  }
  run_lit <- function() {
    q <- trimws(input$q %||% "")
    if (!nzchar(q)) { rv$lit <- list(error = "Type a research question first."); return() }
    # no key of the user's: the Space uses its owner's shared key; when that runs out the panel asks for theirs
    withProgress(message = "Finding what published studies did (about 30 seconds)...", value = 0.3, {
      a <- tryCatch(advisor_ask(q, lit_key()), error = function(e) e)
      rv$lit <- if (inherits(a, "error")) list(error = conditionMessage(a))
                else if (isTRUE(a$summary$need_key)) list(need_key = TRUE, why = if (nzchar(lit_key()))
                  "Gemini refused this key; check it or paste another." else NULL)
                else a
    })
  }
  observeEvent(input$ask_lit_key, run_lit())
  output$lit_ui <- renderUI(advisor_ui(rv$lit))
  # "Design Route X in Biodes": the route's design draft becomes the fixes Biodes starts from (marked as from papers)
  lapply(1:3, function(i) observeEvent(input[[paste0("design_route_", i)]], {
    ro <- rv$lit$summary$routes[[i]]
    if (is.null(ro)) return()
    rv$fix <- draft_fix(ro$draft); rv$kind <- NULL; rv$pop <- NULL; rv$pop_mating <- NULL; rv$route_i <- i
    rv$lit_used <- paste0(
      sprintf("Designing Route %s (from %s): values from these studies are marked \"published studies\"; edit anything.",
              LETTERS[i], ro$based_on),
      # the sampling times are not sent as a treatment, so say them here instead of losing them
      { tp <- attr(rv$fix, "timepoints")
        if (length(tp)) paste0(" The studies sampled at ", paste(unlist(tp[[1]]$levels), collapse = ", "),
                               ": if the same one is measured at each time, answer yes to \"measured more than once\" below.") else "" },
      { oo <- attr(rv$fix, "other_organism")
        if (!is.null(oo)) paste0(" No study on this route is on the organism you asked about, so these values describe work in ",
                                 oo, ": check the unit and the numbers.") else "" })
    run_design(input$defaults)
    session$sendCustomMessage("scroll_to", "design_ui")
  }))
  observeEvent(input$design_scratch, {
    rv$fix <- list(); rv$kind <- NULL; rv$pop <- NULL; rv$pop_mating <- NULL; rv$route_i <- NULL
    rv$lit_used <- "Designing from your question alone (no published studies)."
    run_design(input$defaults)
    session$sendCustomMessage("scroll_to", "design_ui")
  })
  output$lit_used <- renderUI(if (!is.null(rv$lit_used)) div(class = "alert alert-success small", rv$lit_used))
  observeEvent(input$design, {
    rv$fix <- list(); rv$kind <- NULL; rv$pop <- NULL; rv$pop_mating <- NULL; rv$lit_used <- NULL; rv$route_i <- NULL
    rv$a <- NULL; rv$err <- NULL; rv$book <- NULL; rv$spec <- NULL; rv$sim <- NULL; rv$res <- NULL; rv$step <- 0
    if (!nzchar(trimws(input$q %||% ""))) { rv$lit <- NULL; rv$err <- "Type a research question first."; return() }
    run_lit()
    # no routes to choose from (the advisor failed or found none): design from the question at once
    if (!is.null(rv$lit$error) || !length(rv$lit$summary$routes)) {
      if (is.null(rv$lit$need_key)) run_design(input$defaults)
    }
  })
  # the study kind: guessed from the reading (study type, population, mapping goal), changed by the user
  study_kind <- reactive(rv$kind %||% study_kind_guess(rv$spec %||% rv$a$spec %||% list()))
  observeEvent(input$study_kind, rv$kind <- input$study_kind, ignoreInit = TRUE)
  output$pop_summary <- renderUI(population_summary_ui(input, rv$spec %||% rv$a$spec, isTRUE(input$defaults)))
  # a new mating brings its own founders and generations, unless the user already changed those two
  observeEvent(input$pop_mating, {
    spec <- rv$spec %||% rv$a$spec; req(spec, isTRUE(input$defaults))
    old <- population_defaults(spec, rv$pop_mating)$value; new <- population_defaults(spec, input$pop_mating)$value
    if (is.na(input$pop_founders %||% NA) || identical(as.numeric(input$pop_founders), as.numeric(old$parents)))
      updateNumericInput(session, "pop_founders", value = new$parents)
    if (is.na(input$pop_generations %||% NA) || identical(as.numeric(input$pop_generations), as.numeric(old$generations)))
      updateNumericInput(session, "pop_generations", value = new$generations)
    rv$pop_mating <- input$pop_mating
  }, ignoreInit = TRUE)
  run_pop_sim <- function() {
    req(rv$a)
    a <- population_answers(input)
    spec <- rv$spec %||% rv$a$spec
    res <- withProgress(message = "Simitall is breeding the population...", value = 0.4,
      tryCatch(population_simulate(a, spec, input$seed, file.path(root, "study")), error = function(e) e))
    if (inherits(res, "error")) { showNotification(paste("Simitall:", conditionMessage(res)), type = "error", duration = 15); return() }
    spec$population <- a
    writeLines(population_plan_md(a, input$q), file.path(res$dir, "population_plan.md"))
    rv$pop <- res; rv$dir <- res$dir; rv$popn <- (rv$popn %||% 0) + 1
    nav_select("tabs", "simulate")
  }
  observeEvent(input$pop_simulate, run_pop_sim())
  observeEvent(input$pop_simulate2, run_pop_sim())
  output$pop_qtn <- renderTable({ rv$popn; req(rv$pop); population_qtn_table(rv$pop) }, striped = TRUE)
  output$pop_trait <- renderPlot({ rv$popn; req(rv$pop); dark_plot(population_trait_plot(rv$pop)) }, res = 96, bg = pal$surface)
  output$pop_paint <- renderImage({ rv$popn; req(rv$pop, length(rv$pop$figures))
    list(src = rv$pop$figures[1], width = "100%", alt = "Founder painting of 20 simulated individuals") }, deleteFile = FALSE)
  observeEvent(input$pop_save, {
    req(rv$a)
    a <- population_answers(input)
    spec <- rv$spec %||% rv$a$spec
    if (!identical(a$mating, "panel") && !is.null(a$mating)) spec$study_type <- "breeding_genetics"
    spec$population <- a
    d <- file.path(root, "study"); unlink(d, recursive = TRUE); dir.create(d, recursive = TRUE)
    jsonlite::write_json(spec, file.path(d, "study_spec.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")
    writeLines(population_plan_md(a, input$q), file.path(d, "population_plan.md"))
    rv$spec <- spec; rv$dir <- d
    showNotification("Population plan saved; it is in the study folder download.", type = "message")
  })
  # changes made in "Change the plan" go back to Biodes as fixes and win over the text and the defaults
  observeEvent(input$apply_edits, {
    req(rv$a)
    rv$fix <- collect_fix(input, rv$spec %||% rv$a$spec, rv$book, rv$fix)
    run_design(TRUE)
  })
  observeEvent(input$reset_edits, { rv$fix <- list(); run_design(TRUE) })
  # "What counts as a replicate here?": the explanation follows the answers live; applying them writes the unit,
  # replicates, subsamples, measured unit and repeated factor into the design as fixes and redesigns
  output$rep_explain <- renderUI(replicate_explanation_ui(input))
  observeEvent(input$rep_apply, {
    req(rv$a)
    r <- tryCatch(do.call(explain_replication, replicate_answers(input)), error = function(e) e)
    if (inherits(r, "error")) { showNotification(conditionMessage(r), type = "warning"); return() }
    # an unreplicated study cannot be analysed, and Biodes would lay out its minimum instead of what was asked:
    # say so and keep the current design rather than show a layout that does not match the answers
    if (r$n_independent < 2) {
      showNotification(sprintf("With %d independent %s per group there is nothing to compare against. Add more %s units per group (at least 2, better 3 or more), then redesign.",
                               r$n_independent, r$analysis_unit, trimws(input$rep_unit)), type = "warning", duration = 12)
      return()
    }
    f <- rv$fix
    for (nm in names(r$fix)) f[[nm]] <- r$fix[[nm]]
    rv$fix <- f
    run_design(TRUE)
  })
  # answers to Biodes's questions are added to the experiment text, then the text is read again
  observeEvent(input$answer_q, {
    req(rv$a)
    qs <- question_list(rv$a)
    ans <- vapply(seq_along(qs), function(i) trimws(input[[paste0("ans_", i)]] %||% ""), "")
    ans <- ans[nzchar(ans)]
    if (!length(ans)) { showNotification("Type an answer under at least one question first.", type = "warning"); return() }
    ans <- ifelse(grepl("[.!?]$", ans), ans, paste0(ans, "."))
    q <- paste(trimws(input$q), paste(ans, collapse = " "))
    updateTextAreaInput(session, "q", value = q)
    run_design(TRUE, q = q)
  })
  observeEvent(input$use_defaults, { updateCheckboxInput(session, "defaults", value = TRUE); run_design(TRUE) })

  do_simulate <- function() {
    if (rv$step < 1) { showNotification("Design the study first (step 1).", type = "warning"); return() }
    rv$res <- NULL
    withProgress(message = "Simitall is simulating data for this design...", value = 0.4, {
      msgs <- character()
      sf <- rv$simfix
      apply_sim_spec(rv$dir, sf$spec)
      bad <- apply_sim_answers(rv$dir, collect_sim_answers(input, rv$dir))
      if (!is.null(bad)) { showNotification(bad, type = "error", duration = 15); return() }
      msg <- tryCatch(withCallingHandlers(
        { utils::capture.output(simitall_from_biodes(rv$dir, seed = input$seed, n_genes = 1000, effect = sf$args$effect,
                                                     residual_sd = sf$args$residual_sd, interaction_effect = sf$args$interaction_effect,
                                                     params = if (length(sf$params)) sf$params else NULL)); msgs },
        message = function(m) { msgs <<- c(msgs, trimws(conditionMessage(m))); invokeRestart("muffleMessage") }),
        error = function(e) e)
      if (!inherits(msg, "error")) msg <- msgs
      if (inherits(msg, "error")) { showNotification(paste("Simitall:", conditionMessage(msg)), type = "error", duration = 15); return() }
      rv$sim <- msg; rv$step <- 2; rv$simn <- rv$simn + 1   # every view of the simulated files listens to simn
    })
    nav_select("tabs", "simulate")
  }
  observeEvent(input$simulate, do_simulate())
  observeEvent(input$apply_sim, {
    req(rv$step >= 2)
    rv$simfix <- collect_simfix(input, rv$dir, rv$spec, rv$simfix)
    do_simulate()
  })
  observeEvent(input$reset_sim, { rv$simfix <- list(); run_design(TRUE); do_simulate() })
  observeEvent(input$go_sim, do_simulate())
  switch_route <- function(i) {
    ro <- if (is.null(i)) NULL else rv$lit$summary$routes[[i]]
    if (!is.null(i) && is.null(ro)) return()
    rv$fix <- if (is.null(ro)) list() else draft_fix(ro$draft)
    rv$kind <- NULL; rv$pop <- NULL; rv$pop_mating <- NULL; rv$simfix <- list(); rv$route_i <- i
    run_design(input$defaults)
    if (!is.null(rv$a)) do_simulate()
  }
  lapply(1:3, function(i) observeEvent(input[[paste0("sim_route_", i)]], switch_route(i)))
  observeEvent(input$sim_route_scratch, switch_route(NULL))

  do_analyze <- function() {
    if (rv$step < 2) { showNotification("Simulate data first (step 2), or download the folder and fill it with your own data.", type = "warning"); return() }
    withProgress(message = "Bioana is analysing the data...", value = 0.4, {
      res <- tryCatch(bioana_analyze(rv$dir, quiet = TRUE, secondary = FALSE, allow_fallback = TRUE), error = function(e) e)
      if (inherits(res, "error")) { showNotification(paste("Bioana:", conditionMessage(res)), type = "error", duration = 15); return() }
      rv$res <- res; rv$step <- 3
    })
    nav_select("tabs", "analyze")
  }
  observeEvent(input$analyze, do_analyze())
  observeEvent(input$go_ana, do_analyze())

  # the name and what BioCore does, shown until the first design
  output$hero <- renderUI({
    if (!is.null(rv$a) || !is.null(rv$err) || !is.null(rv$lit)) return(NULL)
    div(class = "hero", h1("BioCore"),
        p("Ask any research question in plain English. Biodes designs the experiment, Simitall simulates data for it, ",
          "and Bioana analyses that data to show whether the design can find what you are looking for."))
  })
  # "Report a problem": opens an email with the question, what Biodes made of it and the page, already filled in.
  # The address comes from BIOCORE_REPORT_EMAIL when set (Posit Connect variables), so it can change without a code edit.
  output$report <- renderUI({
    to <- Sys.getenv("BIOCORE_REPORT_EMAIL", "tandukar.nirwan@gmail.com")
    q <- trimws(input$q %||% "")
    made <- if (!is.null(rv$err)) paste("Error:", rv$err) else if (!is.null(rv$book)) design_sentence(rv$spec, rv$book) else "(not designed yet)"
    body <- paste0("My question:\n", substr(q, 1, 1200), "\n\nWhat BioCore made of it:\n", substr(made, 1, 400),
                   "\n\nPage: ", input$tabs %||% "design", " | step reached: ", rv$step, " | seed: ", input$seed,
                   "\n\nWhat looked wrong or what I expected instead:\n\n")
    enc <- function(x) utils::URLencode(x, reserved = TRUE)
    tags$a(class = "report-link", href = sprintf("mailto:%s?subject=%s&body=%s", to, enc("BioCore problem report"), enc(body)),
           target = "_blank", "Report a problem")
  })
  # ---- Design tab ----
  dt <- function(x, n = 8) datatable(x, rownames = FALSE, options = list(pageLength = n, scrollX = TRUE, dom = "tip"))
  # whether the Biodes intent model read this question (BIODES_INTENT_URL), shown on every design
  intent_line <- function(a) {
    fell <- !is.null(rv$reader_failed)
    url <- if (identical(input$reader, "gemini") && !fell) "gemini" else Sys.getenv("BIODES_INTENT_URL")
    who <- if (identical(url, "gemini")) "Gemini" else "Intent model"
    pre <- if (fell) {
      why <- rv$reader_failed
      em <- regmatches(why, regexpr('"message"\\s*:\\s*"[^"]*', why))
      why <- if (length(em)) sub('^"message"\\s*:\\s*"', "", em) else sub("; using rules\\.?$", "", why)
      paste0("Gemini gave no answer (", substr(why, 1, 200), "), so the Biodes model read it instead. ")
    } else ""
    im <- a$spec$analysis$intent
    msg <- if (!nzchar(url)) "Intent model: not connected (BIODES_INTENT_URL is not set); the rules read this question." else
      if (is.null(im)) {
        why <- rv$reader_msg %||% ""
        em <- regmatches(why, regexpr('"message"\\s*:\\s*"[^"]*', why))
        why <- if (length(em)) sub('^"message"\\s*:\\s*"', "", em) else sub("; using rules\\.?$", "", why)
        paste0(who, ": no answer", if (nzchar(why)) paste0(" (", substr(why, 1, 240), ")") else paste0(" from ", url),
               "; the rules read this question.")
      } else {
        fs <- unlist(lapply(im$goal_terms %||% list(), function(t) paste0(t$factor, " (", t$role, ")")))
        sprintf("%s read: goal %s (%s)%s%s%s.", who, im$analysis_goal %||% "?", im$evidence_status %||% "",
                if (length(fs)) paste0("; factors ", paste(fs, collapse = ", ")) else "; no factors",
                if (nzchar(im$response$name %||% "")) paste0("; response ", im$response$name) else "",
                { pp <- a$spec$population; x <- c(if (!is.null(pp$parents)) paste(pp$parents, "founders"), pp$mating %||% NULL,
                    if (!is.null(pp$generations)) paste(pp$generations, "generations"), if (!is.null(pp$offspring_phenotyped)) paste(pp$offspring_phenotyped, "individuals"))
                  if (length(x) && !is.null(im$population)) paste0("; population ", paste(x, collapse = ", ")) else "" })
      }
    div(class = "intent-line", paste0(pre, msg))
  }
  # Biodes's open questions, each with an answer box; answering adds the answers to the text and designs again
  ask_ui <- function(a) {
    qs <- question_list(a)
    if (!length(qs)) return(NULL)
    div(class = "ask",
        h3(sprintf("Biodes needs %d answer%s", length(qs), if (length(qs) == 1) "" else "s")),
        div("Each answer can change the design. Unanswered ones use the defaults listed in the plan below."),
        lapply(seq_along(qs), function(i) tagList(div(class = "q", qs[[i]]),
          textInput(paste0("ans_", i), NULL, "", width = "100%", placeholder = "Your answer, in your own words"))),
        actionButton("answer_q", "Add my answers and redesign", class = "btn-warning mt-2"))
  }
  # when Biodes keeps two readings of a word (measured as part of the response, or applied as a factor), both are
  # shown and the user picks; switching passes the factor list of the other reading back to Biodes as a fix
  readings_ui <- function(spec) {
    rd <- rv$a$spec$analysis$readings
    if (!length(rd)) return(NULL)
    div(class = "ask alt",
        h3("Biodes can read your question two ways"),
        lapply(seq_along(rd), function(i) { r <- rd[[i]]; r$used <- reading_now(r, if (is.null(rv$book)) rv$a$spec else rv$spec)
          tagList(
            div(class = "q", if (identical(r$used, "measured")) "Used now: " else "Other reading: ", r$measured),
            div(class = "q", if (identical(r$used, "applied")) "Used now: " else "Other reading: ", r$applied),
            actionButton(paste0("reading_", i), sprintf("Use the other reading (%s %s)", r$factor$name %||% "",
                                                       if (identical(r$used, "measured")) "as a compared factor" else "as part of what you measure"),
                         class = "btn-outline-primary mt-1 mb-2")) }))
  }
  # one handler per reading slot, made once; the reading in use is read from the current design at click time
  reading_now <- function(r, spec) if ((r$factor$name %||% "") %in% vapply(spec$factors %||% list(), function(f) f$name %||% "", "")) "applied" else "measured"
  for (i in 1:4) local({ k <- i
    observeEvent(input[[paste0("reading_", k)]], {
      r <- (rv$a$spec$analysis$readings %||% list())[k][[1]]; req(r)
      cur <- rv$spec$factors %||% list(); nm <- vapply(cur, function(f) f$name %||% "", "")
      rv$fix$factors <- if (reading_now(r, rv$spec) == "measured") c(cur, list(r$factor)) else cur[nm != (r$factor$name %||% "")]
      run_design(TRUE)
    }, ignoreInit = TRUE)
  })
  plan_ui <- function(a, spec, book) {
    card(fill = FALSE, card_header("Change the plan"),
      div("Every value Biodes used. Change any of them and redesign; the chip shows where each value came from."),
      div(class = "legend-chips my-2", lapply(c("text", "model", "power", "default", "you"), source_chip)),
      editor_ui(a, spec, book, rv$fix),
      div(class = "d-flex gap-2 mt-3",
          actionButton("apply_edits", "Apply changes and redesign", class = "btn-primary"),
          if (length(rv$fix)) actionButton("reset_edits", "Undo my changes", class = "btn-outline-secondary")))
  }
  # the questions, one tab each, most important first: what counts as a replicate (it decides n), then what Biodes
  # could not read (readings and questions), then every value in the plan; replicates need a laid-out design
  question_tabs <- function(spec, plan_spec, book) {
    nq <- length(question_list(rv$a)) + length(rv$a$spec$analysis$readings %||% list())
    tabs <- c(
      if (!is.null(spec)) list(nav_panel("Replicates", replicate_ui(spec, rv$fix))),
      list(nav_panel(if (nq) sprintf("Biodes's questions (%d)", nq) else "Biodes's questions",
                     if (nq) tagList(readings_ui(plan_spec), ask_ui(rv$a)) else div(class = "p-3 text-muted", "Biodes has no open questions about this design."))),
      list(nav_panel("Change the plan", plan_ui(rv$a, plan_spec, book))))
    do.call(navset_underline, c(list(id = "qtabs"), tabs))
  }
  output$design_ui <- renderUI({
    if (is.null(rv$a) && is.null(rv$err)) return(NULL)
    kind <- study_kind()
    if (identical(kind, "population") && !is.null(rv$a)) {
      return(tagList(intent_line(rv$a), study_kind_ui(kind), population_ui(rv$spec %||% rv$a$spec, isTRUE(input$defaults)),
                     tags$details(class = "mt-3", tags$summary("Everything Biodes understood"), verbatimTextOutput("biodes_print"))))
    }
    if (!is.null(rv$err)) {
      return(div(class = "p-2", if (!is.null(rv$a)) tagList(intent_line(rv$a), study_kind_ui(kind, rv$a$spec)),
        div(class = "alert alert-warning",
            strong("Biodes cannot lay this study out yet: "), rv$err,
            if (!isTRUE(input$defaults)) tagList(br(), br(), actionButton("use_defaults", "Use defaults for what's missing", class = "btn-primary")),
            if (isTRUE(input$defaults)) tagList(br(), "Answer the questions below, or add a factor in the plan, and redesign.")),
        if (!is.null(rv$a)) tagList(question_tabs(NULL, rv$a$spec, NULL),
                                    tags$details(class = "mt-3", tags$summary("Everything Biodes understood"), verbatimTextOutput("biodes_print")))))
    }
    spec <- rv$spec
    tagList(
      intent_line(rv$a),
      study_kind_ui(kind, spec),
      div(class = "design-sentence", design_sentence(rv$spec, rv$book)),
      div(class = "design-model", "Model: ", code(spec$analysis$model %||% "")),
      question_tabs(spec, rv$spec, rv$book),
      layout_columns(col_widths = c(5, 7), fill = FALSE,
        card(fill = FALSE, card_header("Randomized layout"), plotOutput("layout_plot", height = "420px")),
        card(fill = FALSE, card_header("Sample sheet (first 200 rows)"), DTOutput("book"))),
      div(class = "my-3", actionButton("go_sim", "Next: simulate data for this design", class = "btn-primary btn-lg")),
      navset_card_pill(
        nav_panel("Replicates by simulation",
          div(class = "my-2", "Simitall simulates this experiment many times at each replicate count, Bioana analyses every copy, ",
              "and the curve shows how often the goal is detected. Use it to choose the number of replicates."),
          layout_columns(col_widths = c(4, 4, 4),
            textInput("sweep_reps", "Replicate counts to try", "2, 3, 4, 6"),
            numericInput("sweep_nsim", "Simulated experiments per count", 5, min = 2, max = 50),
            div(style = "margin-top: 32px;", actionButton("sweep", "Run the replicate simulation", class = "btn-primary"))),
          uiOutput("sweep_ui")),
        nav_panel("Setup risks", div(class = "my-2", "Known problems for this kind of setup, what to do about each, and what to record, with sources."),
                  DTOutput("hazards")),
        nav_panel("Everything Biodes understood", verbatimTextOutput("biodes_print"))))
  })
  output$biodes_print <- renderPrint(print(rv$a))
  output$layout_plot <- renderPlot(dark_plot(layout_plot(rv$book, rv$spec, input$seed)), res = 96, bg = pal$surface)
  output$book <- renderDT(dt(utils::head(rv$book, 200)))
  output$hazards <- renderDT({ h <- hazard_table(rv$a); req(h); dt(h, 10) })

  observeEvent(input$sweep, {
    if (rv$step < 1) { showNotification("Design the study first.", type = "warning"); return() }
    reps <- suppressWarnings(as.integer(strsplit(input$sweep_reps, "[ ,;]+")[[1]])); reps <- sort(unique(reps[!is.na(reps) & reps >= 2]))
    if (!length(reps)) { showNotification("Give replicate counts of 2 or more, e.g. 2, 3, 4, 6.", type = "warning"); return() }
    rv$sweep <- NULL; rv$sweep_err <- NULL
    withProgress(message = sprintf("Simulating %d experiments at each of %d replicate counts...", input$sweep_nsim, length(reps)), value = 0.3, {
      warns <- character()
      p <- tryCatch(withCallingHandlers(
        simitall_power_sweep(rv$dir, reps = reps, n_sim = input$sweep_nsim, seed = input$seed, show = FALSE, allow_fallback = TRUE, max_minutes = 4),
        warning = function(w) { warns <<- c(warns, conditionMessage(w)); invokeRestart("muffleWarning") }), error = function(e) e)
      if (inherits(p, "error")) {
        types <- unique(vapply(datasets(rv$dir), function(x) x$data_type %||% "", ""))
        rv$sweep_err <- paste(c(conditionMessage(p), unique(warns),
                                sprintf("Data in this study: %s. If none of these could be scored, Simitall's replicate simulation does not handle this data type yet.", paste(types, collapse = ", "))),
                              collapse = "\n")
      } else rv$sweep <- p
    })
  })
  output$sweep_ui <- renderUI({
    if (!is.null(rv$sweep_err)) return(div(class = "alert alert-warning", style = "white-space: pre-wrap;", strong("The replicate simulation did not run: "), rv$sweep_err))
    req(rv$sweep)
    tagList(plotOutput("sweep_plot", height = "380px"), verbatimTextOutput("sweep_print"))
  })
  output$sweep_plot <- renderPlot(dark_plot(sweep_plot(rv$sweep)), res = 96, bg = pal$surface)
  output$sweep_print <- renderPrint(print(rv$sweep))

  # ---- Simulate tab ----
  output$sim_ui <- renderUI({
    if (identical(study_kind(), "population") && !is.null(rv$a))
      return(if (is.null(rv$pop)) div(class = "empty-step", "Check the population on the design step, then ",
                                       actionButton("pop_simulate2", "Simulate this population", class = "btn-primary btn-sm"))
             else population_sim_ui(rv$pop))
    if (rv$step < 2) {
      # the design is written but nothing is simulated yet: the one moment the questions can still be answered
      # before a power number exists to rest on them
      qui <- if (rv$step >= 1) sim_questions_ui(rv$dir) else NULL
      return(tagList(
        div(class = "empty-step", "Design a study first, then press ", strong("Next: simulate data"),
            ". Simitall fills the design with data whose true effects are known."),
        if (!is.null(qui)) card(fill = FALSE, card_header("Before simulating"), qui)))
    }
    ds <- datasets(rv$dir, assays_only = TRUE)
    outcome_written <- any(!is.na(sim_data(rv$dir)$meta$primary_outcome))
    pt <- planted_table(rv$dir)
    tagList(
      if (!is.null(rv$lit)) sim_routes_ui(rv$lit, rv$route_i),
      div(class = "design-sentence", sim_sentence(rv$dir, rv$spec)),
      div(class = "design-model", "Bioana should find exactly what was planted; the next step checks it."),
      layout_columns(col_widths = c(5, 7), fill = FALSE,
        card(fill = FALSE, card_header("What Simitall planted"),
             if (!is.null(pt)) tableOutput("planted") else verbatimTextOutput("truth"),
             tags$details(tags$summary("Full simulation record"), tags$style("#truth_full{white-space:pre-wrap;font-size:13px}"), verbatimTextOutput("truth_full"))),
        if (outcome_written) card(fill = FALSE, card_header("Simulated outcome by group"), plotOutput("sim_plot", height = "340px"))
        else if (length(ds)) card(fill = FALSE, card_header(paste("Simulated", ds[[1]]$assay %||% ds[[1]]$id)),
                                  verbatimTextOutput("ds_txt_1"), plotOutput("ds_plot_1", height = "320px"))),
      card(fill = FALSE, card_header("Change the simulation"),
        div("The values Simitall simulated with. Change any of them and simulate again; the chip shows where each came from."),
        div(class = "legend-chips my-2", lapply(c("text", "power", "simdefault", "you"), source_chip)),
        sim_questions_ui(rv$dir),
        sim_editor_ui(rv$dir, rv$spec, rv$simfix),
        div(class = "d-flex gap-2 mt-3",
            actionButton("apply_sim", "Simulate again with these values", class = "btn-primary"),
            if (length(unlist(rv$simfix))) actionButton("reset_sim", "Undo my changes", class = "btn-outline-secondary"))),
      lapply(if (outcome_written) seq_along(ds) else seq_along(ds)[-1], function(i) card(fill = FALSE, card_header(paste("Simulated", ds[[i]]$assay %||% ds[[i]]$id)),
                                               verbatimTextOutput(paste0("ds_txt_", i)), plotOutput(paste0("ds_plot_", i), height = "340px"))),
      lapply(seq_along(ds), function(i) uiOutput(paste0("ds_qc_", i))),
      card(fill = FALSE, card_header("Sample sheet with simulated values (first rows)"), DTOutput("sim_table")),
      div(class = "my-3", actionButton("go_ana", "Next: analyze it and check what Bioana recovers", class = "btn-primary btn-lg")))
  })
  output$planted <- renderTable({ rv$simn; planted_table(rv$dir) }, colnames = TRUE, striped = TRUE)
  output$truth_full <- renderText({ rv$simn; paste(truth_lines(rv$dir), collapse = "\n") })
  output$truth <- renderText({ rv$simn; paste(truth_lines(rv$dir), collapse = "\n") })
  output$sim_plot <- renderPlot({ rv$simn; dark_plot(sim_plot(rv$dir)) }, res = 96, bg = pal$surface)
  observe({
    req(rv$step >= 2); rv$simn
    ds <- datasets(rv$dir, assays_only = TRUE)
    for (i in seq_along(ds)) local({
      k <- i; x <- ds[[k]]
      output[[paste0("ds_txt_", k)]] <- renderText(paste(dataset_lines(rv$dir, x), collapse = "\n"))
      output[[paste0("ds_plot_", k)]] <- renderPlot(dark_plot(dataset_plot(rv$dir, x)), res = 96, bg = pal$surface)
      output[[paste0("ds_qc_", k)]] <- renderUI({ q <- qc_table(rv$dir, x); if (is.null(q)) return(NULL); tagList(h6("Library QC"), renderDT(dt(q, 6))) })
    })
  })
  output$sim_table <- renderDT({
    rv$simn; x <- sim_data(rv$dir)
    t <- if (!is.null(x$counts)) cbind(gene = rownames(x$counts), x$counts)[1:min(200, nrow(x$counts)), ] else utils::head(x$meta[, colSums(!is.na(x$meta)) > 0, drop = FALSE], 200)
    dt(t)
  })
  output$sim_params <- renderDT({ p <- sim_param_table(rv$dir); req(p)
    datatable(p, rownames = FALSE, options = list(pageLength = 25, scrollX = TRUE, dom = "ftip")) |>
      formatStyle("status", backgroundColor = styleEqual(c("used", "available"), c("rgba(43,76,126,.10)", "transparent"))) |>
      formatStyle("set_from", backgroundColor = styleEqual(c("default"), c("rgba(138,90,0,.12)"))) })

  # ---- Analyze tab ----
  output$ana_ui <- renderUI({
    if (identical(study_kind(), "population") && !is.null(rv$a))
      return(div(class = "empty-step", "Analysis is not available for population studies yet."))
    if (rv$step < 3) return(div(class = "empty-step", "Simulate data first, then press ", strong("Next: analyze it"),
                                ". Bioana fits the design's model and scores how much of the planted truth it recovered."))
    rt <- recovery_table(rv$res, rv$dir)
    fids <- Filter(function(id) !is.null(feature_plot(rv$res, rv$dir, id)), names(rv$res$results))
    tagList(
      card(card_header("Did Bioana recover what Simitall planted?"), tableOutput("rec_summary")),
      lapply(fids, function(id) card(card_header(paste("Every feature:", id)), plotOutput(paste0("fp_", id), height = "400px"))),
      if (!is.null(recovery_plot(rv$res, rv$dir))) card(card_header("Planted vs estimated effects"), plotOutput("rec_plot", height = "380px")),
      lapply(Filter(function(id) !is.null(analysis_param_table(rv$res, id)), names(rv$res$summary$analyses)), function(id)
        card(card_header(paste("How Bioana analysed it:", id)),
             div(class = "text-muted small mb-2", "Every analysis choice, where it came from, and the alternatives (pass them as params to bioana_analyze)."),
             DTOutput(paste0("ap_", id)))),
      lapply(names(rt), function(id) card(card_header(paste("Recovery table:", id)), DTOutput(paste0("rec_", id)))),
      lapply(names(rv$res$results), function(id) if (is.data.frame(rv$res$results[[id]])) card(card_header(paste("Results:", id)), DTOutput(paste0("res_", id)))))
  })
  output$rec_summary <- renderTable({ r <- recovery_rows(rv$res, rv$dir); r[, colSums(r != "") > 0, drop = FALSE] })
  output$rec_plot <- renderPlot(dark_plot(recovery_plot(rv$res, rv$dir)), res = 96, bg = pal$surface)
  observe({
    req(rv$res)
    rt <- recovery_table(rv$res, rv$dir)
    for (id in names(rt)) local({ i <- id; output[[paste0("rec_", i)]] <- renderDT(dt(rt[[i]])) })
    for (id in names(rv$res$summary$analyses)) local({ i <- id; a <- analysis_param_table(rv$res, i)
      if (!is.null(a)) output[[paste0("ap_", i)]] <- renderDT(datatable(a, rownames = FALSE, options = list(dom = "t", pageLength = 50, scrollX = TRUE))) })
    for (id in names(rv$res$results)) local({
      i <- id
      output[[paste0("fp_", i)]] <- renderPlot(dark_plot(feature_plot(rv$res, rv$dir, i)), res = 96, bg = pal$surface)
      r <- rv$res$results[[i]]
      if (is.data.frame(r)) { num <- vapply(r, is.numeric, logical(1)); r[num] <- lapply(r[num], function(v) signif(v, 3))
        output[[paste0("res_", i)]] <- renderDT(dt(r[order(r$padj %||% seq_len(nrow(r))), , drop = FALSE])) }
    })
  })

  output$zip <- downloadHandler(
    filename = function() "biocore_study.zip",
    content = function(file) {
      if (is.null(rv$dir)) { tf <- file.path(root, "README.txt"); dir.create(root, showWarnings = FALSE); writeLines("Design a study first.", tf); zip::zip(file, tf, mode = "cherry-pick"); return() }
      zip::zip(file, list.files(rv$dir, recursive = TRUE), root = rv$dir)
    })
  session$onSessionEnded(function() unlink(root, recursive = TRUE))
}

shinyApp(ui, server)
