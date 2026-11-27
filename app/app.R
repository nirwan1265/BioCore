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
if (FALSE) { library(lme4); library(lmerTest); library(emmeans); library(survival); library(coxme); library(glmmTMB)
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
  "Short prompt (Biodes fills the rest with defaults)" =
    "rnaseq arabidopsis in low nitrogen experiment. design it.")

green <- "#2f6b4f"
theme <- bs_theme(version = 5, primary = green, base_font = font_collection("system-ui", "-apple-system", "Segoe UI", "Helvetica", "Arial", "sans-serif"))

ui <- page_sidebar(
  title = div(strong("BioCore"), span(class = "text-muted ms-2 fs-6", "design → simulate → analyze, in plain English")),
  theme = theme,
  fillable = FALSE,
  sidebar = sidebar(
    width = 380,
    textAreaInput("q", "Your experiment", value = examples[[1]], rows = 9, width = "100%",
                  placeholder = "e.g. RNA-seq of maize roots under low and high nitrogen, 4 plants per condition"),
    selectInput("ex", "Or start from an example", choices = c("Choose an example..." = "", examples)),
    checkboxInput("defaults", "Fill anything I didn't say with defaults (each one is listed)", value = TRUE),
    numericInput("seed", "Random seed", 2026, min = 1, step = 1),
    actionButton("design", "1. Design it (Biodes)", class = "btn-primary w-100"),
    actionButton("simulate", "2. Simulate data (Simitall)", class = "btn-outline-primary w-100"),
    actionButton("analyze", "3. Analyze (Bioana)", class = "btn-outline-primary w-100"),
    hr(),
    downloadButton("zip", "Download the study folder (.zip)", class = "btn-outline-secondary w-100"),
    div(class = "small text-muted mt-2",
        "Everything runs in R on the server. The folder holds the design, layout, metadata sheet, simulated data, ",
        "the planted truth and Bioana's results.")
  ),
  navset_card_underline(
    id = "tabs",
    nav_panel("Design", value = "design", uiOutput("design_ui")),
    nav_panel("Simulate", value = "simulate", uiOutput("sim_ui")),
    nav_panel("Analyze", value = "analyze", uiOutput("ana_ui")),
    nav_panel("About", value = "about",
              div(class = "p-2",
                  tags$img(src = "bio_suite.svg", style = "max-width: 900px; width: 100%;"),
                  p(class = "mt-3", strong("Biodes"), " reads a plain-English description and turns it into a statistically defensible design: ",
                    "experimental unit, blocking, randomized layout, model and the analysis goal. ",
                    strong("Simitall"), " simulates data for that exact design with known effects. ",
                    strong("Bioana"), " analyses the data with published packages and scores how much of the planted truth it recovered."),
                  p("Source: ", a("Biodes", href = "https://github.com/nirwan1265/BioDesignGPT"), " · ",
                    a("Simitall", href = "https://github.com/nirwan1265/simitall"), " · ",
                    a("Bioana", href = "https://github.com/nirwan1265/Bioana"), " · ",
                    a("BioCore (this app)", href = "https://github.com/nirwan1265/BioCore"))))
  )
)

server <- function(input, output, session) {
  rv <- reactiveValues(a = NULL, spec = NULL, book = NULL, dir = NULL, err = NULL, sim = NULL, res = NULL, step = 0)
  root <- file.path(tempdir(), paste0("biocore_", session$token))

  observeEvent(input$ex, if (nzchar(input$ex)) updateTextAreaInput(session, "q", value = input$ex))

  run_design <- function(use_defaults) {
    rv$err <- NULL; rv$book <- NULL; rv$sim <- NULL; rv$res <- NULL; rv$step <- 0
    withProgress(message = "Biodes is designing the study...", value = 0.3, {
      a <- tryCatch(studyforge_ask(input$q), error = function(e) e)
      if (inherits(a, "error")) { rv$err <- conditionMessage(a); return() }
      rv$a <- a
      s <- fill_layout_defaults(a$spec, reps = isTRUE(use_defaults), practice = a$practice)
      rv$spec <- s
      book <- tryCatch(layout_from_spec(s, seed = input$seed), error = function(e) e)
      if (inherits(book, "error")) { rv$err <- conditionMessage(book); return() }
      d <- file.path(root, "study"); unlink(d, recursive = TRUE); dir.create(d, recursive = TRUE)
      write_design_package(book, s, d)
      rv$book <- book; rv$dir <- d; rv$step <- 1
    })
  }
  observeEvent(input$design, run_design(input$defaults))
  observeEvent(input$use_defaults, { updateCheckboxInput(session, "defaults", value = TRUE); run_design(TRUE) })

  do_simulate <- function() {
    if (rv$step < 1) { showNotification("Design the study first (step 1).", type = "warning"); return() }
    rv$res <- NULL
    withProgress(message = "Simitall is simulating data for this design...", value = 0.4, {
      msgs <- character()
      msg <- tryCatch(withCallingHandlers(
        { utils::capture.output(simitall_from_biodes(rv$dir, seed = input$seed, n_genes = 1000)); msgs },
        message = function(m) { msgs <<- c(msgs, trimws(conditionMessage(m))); invokeRestart("muffleMessage") }),
        error = function(e) e)
      if (!inherits(msg, "error")) msg <- msgs
      if (inherits(msg, "error")) { showNotification(paste("Simitall:", conditionMessage(msg)), type = "error", duration = 15); return() }
      rv$sim <- msg; rv$step <- 2
    })
    nav_select("tabs", "simulate")
  }
  observeEvent(input$simulate, do_simulate())
  observeEvent(input$go_sim, do_simulate())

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

  # ---- Design tab ----
  output$design_ui <- renderUI({
    if (is.null(rv$a) && is.null(rv$err)) return(div(class = "p-3 text-muted", "Describe an experiment on the left and press ", strong("1. Design it"), "."))
    if (!is.null(rv$err)) {
      return(div(class = "p-2",
        div(class = "alert alert-warning",
            strong("Biodes could not lay this study out yet: "), rv$err,
            if (!isTRUE(input$defaults)) tagList(br(), br(), actionButton("use_defaults", "Use defaults for what's missing", class = "btn-primary")),
            if (isTRUE(input$defaults)) tagList(br(), "Add the missing detail (for example the treatments being compared) to your text and design again.")),
        if (!is.null(rv$a)) tagList(h5("What Biodes understood and would ask"), verbatimTextOutput("biodes_print"))))
    }
    tagList(
      layout_columns(col_widths = c(5, 7),
        card(card_header("The design"), tableOutput("facts")),
        card(card_header("Randomized layout"), plotOutput("layout_plot", height = "380px"))),
      if (!is.null(assumption_table(rv$spec)))
        card(card_header("Assumed because your text did not say (change them by saying so)"), tableOutput("assumed")),
      card(card_header("Field book / sample sheet (first 200 rows)"), DTOutput("book")),
      accordion(open = FALSE, accordion_panel("Full Biodes output (questions, candidate designs, published practice)", verbatimTextOutput("biodes_print"))),
      div(class = "mt-2", "Next: ", actionLink("go_sim", strong("simulate data for this design →"))))
  })
  output$biodes_print <- renderPrint(print(rv$a))
  output$facts <- renderTable(design_facts(read_json_list(file.path(rv$dir, "study_spec.json")) %||% rv$spec, rv$book), colnames = FALSE)
  output$assumed <- renderTable(assumption_table(rv$spec))
  output$layout_plot <- renderPlot(layout_plot(rv$book, rv$spec, input$seed), res = 96)
  output$book <- renderDT(datatable(utils::head(rv$book, 200), rownames = FALSE, options = list(pageLength = 8, scrollX = TRUE, dom = "tip")))

  # ---- Simulate tab ----
  output$sim_ui <- renderUI({
    if (rv$step < 2) return(div(class = "p-3 text-muted", "After designing, press ", strong("2. Simulate data"), ": Simitall fills the design with data whose true effects are known."))
    tagList(
      div(class = "alert alert-success", paste(rv$sim, collapse = " ")),
      layout_columns(col_widths = c(7, 5),
        card(card_header("What Simitall planted (the truth Bioana should recover)"), tags$style("#truth{white-space:pre-wrap;font-size:13px}"), verbatimTextOutput("truth")),
        card(card_header("Simulated data"), plotOutput("sim_plot", height = "360px"))),
      card(card_header("Simulated data (first rows)"), DTOutput("sim_table")),
      div(class = "mt-2", "Next: ", actionLink("go_ana", strong("analyze it and check what Bioana recovers \u2192"))))
  })
  output$truth <- renderText(paste(truth_lines(rv$dir), collapse = "\n"))
  output$sim_plot <- renderPlot(sim_plot(rv$dir), res = 96)
  output$sim_table <- renderDT({
    x <- sim_data(rv$dir)
    t <- if (!is.null(x$counts)) cbind(gene = rownames(x$counts), x$counts)[1:min(200, nrow(x$counts)), ] else utils::head(x$meta[, colSums(!is.na(x$meta)) > 0, drop = FALSE], 200)
    datatable(t, rownames = FALSE, options = list(pageLength = 8, scrollX = TRUE, dom = "tip"))
  })

  # ---- Analyze tab ----
  output$ana_ui <- renderUI({
    if (rv$step < 3) return(div(class = "p-3 text-muted", "After simulating, press ", strong("3. Analyze"), ": Bioana fits the design's model and scores what it recovered."))
    rt <- recovery_table(rv$res, rv$dir)
    tagList(
      card(card_header("Did Bioana recover what Simitall planted?"), tableOutput("rec_summary")),
      if (!is.null(recovery_plot(rv$res, rv$dir))) card(card_header("Planted vs estimated"), plotOutput("rec_plot", height = "380px")),
      lapply(names(rt), function(id) card(card_header(paste("Recovery table:", id)), DTOutput(paste0("rec_", id)))))
  })
  output$rec_summary <- renderTable(recovery_summary(rv$res, rv$dir)[, c("data", "engine", "goal", "recovered")])
  output$rec_plot <- renderPlot(recovery_plot(rv$res, rv$dir), res = 96)
  observe({
    req(rv$res)
    rt <- recovery_table(rv$res, rv$dir)
    for (id in names(rt)) local({
      i <- id
      output[[paste0("rec_", i)]] <- renderDT(datatable(rt[[i]], rownames = FALSE, options = list(pageLength = 8, scrollX = TRUE, dom = "tip")))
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
