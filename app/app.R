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
  rv <- reactiveValues(a = NULL, spec = NULL, book = NULL, dir = NULL, err = NULL, sim = NULL, res = NULL, step = 0, sweep = NULL, sweep_err = NULL)
  root <- file.path(tempdir(), paste0("biocore_", session$token))

  observeEvent(input$ex, if (nzchar(input$ex)) updateTextAreaInput(session, "q", value = input$ex))

  run_design <- function(use_defaults) {
    rv$err <- NULL; rv$book <- NULL; rv$sim <- NULL; rv$res <- NULL; rv$step <- 0; rv$sweep <- NULL; rv$sweep_err <- NULL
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
      r0 <- as.integer(s$design$reps %||% 3)
      updateTextInput(session, "sweep_reps", value = paste(sort(unique(pmax(2L, c(2L, r0, r0 + 2L, 2L * r0)))), collapse = ", "))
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
  dt <- function(x, n = 8) datatable(x, rownames = FALSE, options = list(pageLength = n, scrollX = TRUE, dom = "tip"))
  # whether the Biodes intent model read this question (BIODES_INTENT_URL), shown on every design
  intent_line <- function(a) {
    url <- Sys.getenv("BIODES_INTENT_URL")
    im <- a$spec$analysis$intent
    msg <- if (!nzchar(url)) "Intent model: not connected (BIODES_INTENT_URL is not set); the rules read this question." else
      if (is.null(im)) paste0("Intent model: no answer from ", url, "; the rules read this question.") else {
        fs <- unlist(lapply(im$goal_terms %||% list(), function(t) paste0(t$factor, " (", t$role, ")")))
        sprintf("Intent model read: goal %s (%s)%s%s.", im$analysis_goal %||% "?", im$evidence_status %||% "",
                if (length(fs)) paste0("; factors ", paste(fs, collapse = ", ")) else "; no factors",
                if (nzchar(im$response$name %||% "")) paste0("; response ", im$response$name) else "")
      }
    div(class = "small text-muted mb-2", msg)
  }
  output$design_ui <- renderUI({
    if (is.null(rv$a) && is.null(rv$err)) return(div(class = "p-3 text-muted", "Describe an experiment on the left and press ", strong("1. Design it"), "."))
    if (!is.null(rv$err)) {
      return(div(class = "p-2", if (!is.null(rv$a)) intent_line(rv$a),
        div(class = "alert alert-warning",
            strong("Biodes could not lay this study out yet: "), rv$err,
            if (!isTRUE(input$defaults)) tagList(br(), br(), actionButton("use_defaults", "Use defaults for what's missing", class = "btn-primary")),
            if (isTRUE(input$defaults)) tagList(br(), "Add the missing detail (for example the treatments being compared) to your text and design again.")),
        if (!is.null(rv$a)) tagList(h5("What Biodes understood and would ask"), verbatimTextOutput("biodes_print"))))
    }
    tagList(intent_line(rv$a), navset_underline(
      nav_panel("Design",
        layout_columns(col_widths = c(5, 7),
          card(card_header("The design"), tableOutput("facts")),
          card(card_header("Randomized layout"), plotOutput("layout_plot", height = "380px"))),
        card(card_header("Field book / sample sheet (first 200 rows)"), DTOutput("book")),
        div(class = "mt-2", "Next: ", actionLink("go_sim", strong("simulate data for this design →")))),
      nav_panel("Plan & parameters",
        div(class = "text-muted small my-2", "Every value in this design, where it came from, and what else you could choose. ",
            "Change any of them by saying so in your text and designing again."),
        DTOutput("plan")),
      nav_panel("Replicates (by simulation)",
        div(class = "my-2", "Simitall simulates this experiment many times at each replicate count, Bioana analyses every copy, ",
            "and the curve shows how often the goal is detected. This is how to choose the number of replicates."),
        layout_columns(col_widths = c(4, 4, 4),
          textInput("sweep_reps", "Replicate counts to try", "2, 3, 4, 6"),
          numericInput("sweep_nsim", "Simulated experiments per count", 5, min = 2, max = 50),
          div(style = "margin-top: 32px;", actionButton("sweep", "Run the replicate simulation", class = "btn-primary"))),
        uiOutput("sweep_ui")),
      nav_panel("Setup risks", div(class = "text-muted small my-2", "Known problems for this kind of setup, what to do about each, and what to record. Each comes with its source."),
                DTOutput("hazards")),
      nav_panel("Questions to answer", div(class = "text-muted small my-2", "Answering these in your text changes the design. Biodes used defaults for the ones you did not answer."),
                uiOutput("questions")),
      nav_panel("Full Biodes output", verbatimTextOutput("biodes_print"))))
  })
  output$biodes_print <- renderPrint(print(rv$a))
  output$facts <- renderTable(design_facts(read_json_list(file.path(rv$dir, "study_spec.json")) %||% rv$spec, rv$book), colnames = FALSE)
  output$layout_plot <- renderPlot(layout_plot(rv$book, rv$spec, input$seed), res = 96)
  output$book <- renderDT(dt(utils::head(rv$book, 200)))
  output$plan <- renderDT(datatable(plan_table(rv$a, read_json_list(file.path(rv$dir, "study_spec.json")) %||% rv$spec, rv$book), rownames = FALSE,
                                    options = list(dom = "t", pageLength = 50, scrollX = TRUE)) |>
                            formatStyle("from", backgroundColor = styleEqual(c("your text"), c("#e8f3ec"), default = "#fff7e0")))
  output$hazards <- renderDT({ h <- hazard_table(rv$a); req(h); dt(h, 10) })
  output$questions <- renderUI(tags$ol(lapply(question_list(rv$a), tags$li)))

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
  output$sweep_plot <- renderPlot(sweep_plot(rv$sweep), res = 96)
  output$sweep_print <- renderPrint(print(rv$sweep))

  # ---- Simulate tab ----
  output$sim_ui <- renderUI({
    if (rv$step < 2) return(div(class = "p-3 text-muted", "After designing, press ", strong("2. Simulate data"), ": Simitall fills the design with data whose true effects are known."))
    ds <- datasets(rv$dir, assays_only = TRUE)
    outcome_written <- any(!is.na(sim_data(rv$dir)$meta$primary_outcome))
    navset_underline(
      nav_panel("Data",
        div(class = "alert alert-success mt-2", paste(rv$sim, collapse = " ")),
        card(card_header("What Simitall planted (the truth Bioana should recover)"), tags$style("#truth{white-space:pre-wrap;font-size:13px}"), verbatimTextOutput("truth")),
        lapply(seq_along(ds), function(i) card(card_header(paste("Simulated", ds[[i]]$assay %||% ds[[i]]$id)),
                                               verbatimTextOutput(paste0("ds_txt_", i)), plotOutput(paste0("ds_plot_", i), height = "340px"),
                                               uiOutput(paste0("ds_qc_", i)))),
        if (outcome_written) card(card_header("Simulated outcome"), plotOutput("sim_plot", height = "340px")),
        card(card_header("Sample sheet with simulated values (first rows)"), DTOutput("sim_table")),
        div(class = "mt-2", "Next: ", actionLink("go_ana", strong("analyze it and check what Bioana recovers →")))),
      nav_panel("Parameters",
        div(class = "text-muted small my-2", "Used = the value Simitall simulated with, and where it came from. Available = other knobs this simulator has, ",
            "left at their defaults; say them in your text (or ask for them) to change the simulation."),
        DTOutput("sim_params")))
  })
  output$truth <- renderText(paste(truth_lines(rv$dir), collapse = "\n"))
  output$sim_plot <- renderPlot(sim_plot(rv$dir), res = 96)
  observe({
    req(rv$step >= 2)
    ds <- datasets(rv$dir, assays_only = TRUE)
    for (i in seq_along(ds)) local({
      k <- i; x <- ds[[k]]
      output[[paste0("ds_txt_", k)]] <- renderText(paste(dataset_lines(rv$dir, x), collapse = "\n"))
      output[[paste0("ds_plot_", k)]] <- renderPlot(dataset_plot(rv$dir, x), res = 96)
      output[[paste0("ds_qc_", k)]] <- renderUI({ q <- qc_table(rv$dir, x); if (is.null(q)) return(NULL); tagList(h6("Library QC"), renderDT(dt(q, 6))) })
    })
  })
  output$sim_table <- renderDT({
    x <- sim_data(rv$dir)
    t <- if (!is.null(x$counts)) cbind(gene = rownames(x$counts), x$counts)[1:min(200, nrow(x$counts)), ] else utils::head(x$meta[, colSums(!is.na(x$meta)) > 0, drop = FALSE], 200)
    dt(t)
  })
  output$sim_params <- renderDT({ p <- sim_param_table(rv$dir); req(p)
    datatable(p, rownames = FALSE, options = list(pageLength = 25, scrollX = TRUE, dom = "ftip")) |>
      formatStyle("status", backgroundColor = styleEqual(c("used", "available"), c("#e8f3ec", "#f4f4f4"))) |>
      formatStyle("set_from", backgroundColor = styleEqual(c("default"), c("#fff7e0"))) })

  # ---- Analyze tab ----
  output$ana_ui <- renderUI({
    if (rv$step < 3) return(div(class = "p-3 text-muted", "After simulating, press ", strong("3. Analyze"), ": Bioana fits the design's model and scores what it recovered."))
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
  output$rec_plot <- renderPlot(recovery_plot(rv$res, rv$dir), res = 96)
  observe({
    req(rv$res)
    rt <- recovery_table(rv$res, rv$dir)
    for (id in names(rt)) local({ i <- id; output[[paste0("rec_", i)]] <- renderDT(dt(rt[[i]])) })
    for (id in names(rv$res$summary$analyses)) local({ i <- id; a <- analysis_param_table(rv$res, i)
      if (!is.null(a)) output[[paste0("ap_", i)]] <- renderDT(datatable(a, rownames = FALSE, options = list(dom = "t", pageLength = 50, scrollX = TRUE))) })
    for (id in names(rv$res$results)) local({
      i <- id
      output[[paste0("fp_", i)]] <- renderPlot(feature_plot(rv$res, rv$dir, i), res = 96)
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
