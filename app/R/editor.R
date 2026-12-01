# The editable plan: every value Biodes used, where it came from, its typical range, and an input to change it.
# A change is passed back to Biodes as a fix (studyforge_ask(fix = ...)), so it wins over the text and the defaults.

goal_choices <- c(
  "Difference between treatments" = "treatment_effect", "Whether one factor changes another's effect" = "interaction",
  "Change over time" = "time_course", "Trend with dose or rate" = "trend", "Time until an event" = "survival",
  "Effect of a measured variable" = "regression", "Marker-trait association (GWAS)" = "association",
  "QTL mapping in a cross" = "qtl_mapping", "Genomic prediction" = "genomic_prediction",
  "Heritability / variance components" = "variance_components", "Ranking entries" = "ranking",
  "Two traits related" = "correlation", "Two methods agree" = "agreement", "Expected ratio (e.g. 3:1)" = "expected_ratio",
  "Taxa that differ (microbiome)" = "differential_abundance", "Classify groups from features" = "biomarker_classification")

type_choices <- c("Measured on a scale (continuous)" = "continuous", "Count" = "count", "Yes / no" = "binary",
                  "Proportion" = "proportion", "Scores or classes (ordinal)" = "ordinal", "Time to an event" = "survival")

str1 <- function(x) { x <- unlist(x); if (length(x)) as.character(x[1]) else "" }
num1 <- function(x) { x <- suppressWarnings(as.numeric(unlist(x))); if (length(x) && !is.na(x[1])) x[1] else NA_real_ }

# where a value came from: you (in the app), the intent model, a power calculation, published studies, a default, or the text
value_source <- function(path, spec, fix, has_value = TRUE) {
  if (path %in% names(fix)) return("you")
  a <- paste(unlist(spec$assumptions[[path]]), collapse = " ")
  if (nzchar(a)) {
    if (grepl("intent model", a)) return("model")
    if (grepl("a-priori power|power calculation", a)) return("power")
    if (grepl("published", a)) return("published")
    return("default")
  }
  if (!has_value) return("unset")
  "text"
}
source_chip <- function(src) {
  lab <- c(you = "you set it", model = "intent model", power = "power calculation", published = "published studies",
           default = "Biodes default", simdefault = "Simitall default", text = "your text", unset = "not set")[[src]]
  span(class = paste("src-chip src", src), lab)
}

# one row: what it is and why (left), the input (middle), where it came from and its typical range (right)
param_row <- function(label, why, input, src, range = NULL) {
  div(class = "prow",
      div(class = "prow-label", div(class = "prow-name", label), div(class = "prow-why", why)),
      div(class = "prow-input", input),
      div(class = "prow-meta", source_chip(src), if (!is.null(range)) div(class = "prow-range", range)))
}

reps_range <- function(a, spec) {
  pr <- a$practice$summary
  pub <- if (is.data.frame(pr) && nrow(pr) && !is.na(pr$reps_median))
    sprintf("Published %s in %s: median %s (middle half %s to %s). ", pr$technique, pr$organism,
            pr$reps_median, pr$reps_q25, pr$reps_q75) else ""
  pw <- spec$power
  pow <- if (!is.null(pw$n_per_group)) sprintf("Power calculation: %s per %s level%s. ", pw$n_per_group, pw$factor %||% "group",
                                                if (length(pw$crossed_with)) paste0(", shared across ", paste(pw$crossed_with, collapse = ", ")) else "") else ""
  paste0(pow, pub, "Usual: 3 to 6 plots or pots, 6 to 15 animals, 3 to 6 RNA-seq libraries per group.")
}

editor_ui <- function(a, spec, book, fix) {
  qtext <- tolower(a$question %||% "")
  # alpha and power are defaults unless the text states them
  stated <- function(path, pattern) if (path %in% names(fix)) "you" else if (grepl(pattern, qtext, perl = TRUE)) "text" else "default"
  f <- spec$factors %||% list()
  pw <- spec$power %||% list()
  eu <- spec$experimental_unit; eu <- if (is.list(eu)) str1(eu$name %||% eu$unit %||% eu) else str1(eu)
  ytype <- str1(spec$primary_outcome$type) %||% ""
  goal <- str1(spec$analysis$goals)
  designs <- tryCatch(eval(formals(studyforge::make_design)$design), error = function(e) c("rcbd", "crd", "factorial"))
  cur_design <- attr(book, "design") %||% str1(spec$design$chosen)
  factor_rows <- lapply(seq_along(f), function(i) {
    x <- f[[i]]
    lv <- unlist(x$levels); if (!length(lv) && !is.null(x$n_levels)) lv <- paste0(x$name, "_", seq_len(x$n_levels))
    named <- length(unlist(x$levels)) > 0 && !all(grepl(paste0("^", x$name, "_[0-9]+$"), lv))
    fa <- paste(unlist(spec$assumptions[[paste0("factors.", x$name)]]), collapse = "")
    src <- if ("factors" %in% names(fix)) "you" else if (grepl("intent model", fa)) "model" else if (nzchar(fa)) "default" else if (named) "text" else "default"
    param_row(paste("Factor:", x$name),
              if (i == 1) "The first factor is the treatment the goal is about. Its first level is the reference every comparison is made against."
              else "Crossed with the factors above. Remove it if it is not something you compare.",
              div(textInput(paste0("f_lv_", i), NULL, paste(lv, collapse = ", "), width = "100%"),
                  checkboxInput(paste0("f_rm_", i), "Remove this factor", FALSE)),
              src, "Levels separated by commas, reference first. 2 to 6 levels is usual; more than 20 entries needs incomplete blocks.")
  })
  pop <- spec$population %||% list()
  pp <- tryCatch(studyforge::population_plan(spec), error = function(e) NULL)
  pop_rows <- if (!is.null(pp)) list(
    h4(class = "group-h", "Making the inbred lines"),
    param_row("Generations of selfing", "How many times each line is selfed (or sib-mated) before the trial. 5 to 6 gives about 97 to 98% homozygous lines.",
              numericInput("p_gen", NULL, num1(pop$generations), min = 1, max = 12, step = 1, width = "100%"),
              value_source("population.generations", spec, fix), "4 to 8; each generation is one season unless you use off-season nurseries."),
    param_row("Lines to reach the trial", "Inbred lines alive in the last generation; they become the entries of the trial.",
              numericInput("p_lines", NULL, attr(pp, "lines"), min = 10, max = 5000, step = 10, width = "100%"),
              value_source("population.lines", spec, fix), "QTL mapping: 150 to 300 lines; selecting new varieties: as many as the trial can hold."),
    param_row("Starting point", "F1 of a cross between two parents, or S0 plants of one genotype or population.",
              selectInput("p_start", NULL, c("F1 of a cross" = "F1", "S0: one genotype or population" = "S0"),
                          selected = toupper(str1(pop$start) %||% "F1") %|e|% "F1", width = "100%"),
              value_source("population.start", spec, fix), "Selfing one inbred genotype only keeps it as it is; segregating material is what makes new lines.")) else NULL
  tagList(
    pop_rows,
    h4(class = "group-h", "What is compared"),
    factor_rows,
    param_row("Add a factor", "Something you vary on purpose (a treatment, genotype, dose, time). Leave empty to add nothing.",
              layout_columns(col_widths = c(5, 7), textInput("f_new_name", NULL, "", placeholder = "name, e.g. diet"),
                             textInput("f_new_lv", NULL, "", placeholder = "levels, e.g. control, high fat")),
              "unset", NULL),
    param_row("Goal", "The test that answers your question.",
              selectInput("p_goal", NULL, goal_choices, selected = if (nzchar(goal)) goal else "treatment_effect", width = "100%"),
              if (nzchar(goal)) value_source("analysis.goals", spec, fix) else "default", "Treatment effect compares levels; interaction asks whether one factor changes another's effect."),
    h4(class = "group-h", "Units and replicates"),
    param_row("Experimental unit", "What one treatment is applied to independently (one pot, one plot, one mouse). Leaves or pups from it are subsamples, not replicates.",
              textInput("p_unit", NULL, eu, placeholder = "e.g. one female mouse", width = "100%"),
              value_source("experimental_unit", spec, fix, nzchar(eu)), "Name the thing you randomize; a cage or litter is the unit when the treatment is given to it."),
    param_row("Replicates", "Independent units per treatment combination. This sets the total and the power.",
              numericInput("p_reps", NULL, num1(spec$design$reps), min = 2, max = 200, step = 1, width = "100%"),
              value_source("design.reps", spec, fix), reps_range(a, spec)),
    param_row("Design", "How units are grouped and randomized. Blocks absorb benches, days or field strips.",
              selectInput("p_design", NULL, unique(c(cur_design, designs)), selected = cur_design, width = "100%"),
              if ("design.chosen" %in% names(fix)) "you" else "default",
              "rcbd: complete blocks; crd: no blocks; factorial: two or more factors crossed; split: one factor on whole plots; alpha: incomplete blocks for many entries."),
    h4(class = "group-h", "Outcome and power"),
    param_row("Primary outcome", "The one measurement the study is sized for; others are secondary.",
              textInput("p_outcome", NULL, str1(spec$primary_outcome$name), placeholder = "e.g. pregnancy rate", width = "100%"),
              value_source("primary_outcome.name", spec, fix, nzchar(str1(spec$primary_outcome$name))), NULL),
    param_row("Outcome type", "Decides the statistical test and the power formula.",
              selectInput("p_type", NULL, type_choices, selected = if (nzchar(ytype)) ytype else "continuous", width = "100%"),
              value_source("primary_outcome.type", spec, fix, nzchar(ytype)), "Yes/no outcomes need many more units than measured ones for the same difference."),
    param_row("Expected proportions (yes/no outcomes)", "The share with the outcome in the reference level and in the treatment, e.g. 0.9 and 0.6.",
              layout_columns(col_widths = c(6, 6),
                             numericInput("p_p1", "reference", num1(pw$p_reference), min = 0, max = 1, step = 0.05),
                             numericInput("p_p2", "treatment", num1(pw$p_treatment), min = 0, max = 1, step = 0.05)),
              value_source("power.p_reference", spec, fix, !is.na(num1(pw$p_reference))), "Between 0 and 1; from pilot data or a published study."),
    param_row("Smallest difference worth detecting", "For measured outcomes: in the outcome's units (e.g. 0.5 g, 10 cm).",
              numericInput("p_mdd", NULL, num1(pw$minimum_detectable_difference), min = 0, width = "100%"),
              value_source("power.minimum_detectable_difference", spec, fix, !is.na(num1(pw$minimum_detectable_difference))),
              "Biodes never guesses it; without it the power uses a medium effect (Cohen's d = 0.5)."),
    param_row("Standard deviation between units", "Spread among units treated alike, same units as the difference.",
              numericInput("p_sd", NULL, num1(pw$residual_sd), min = 0, width = "100%"),
              value_source("power.residual_sd", spec, fix, !is.na(num1(pw$residual_sd))), "From pilot data or a similar published study."),
    param_row("Significance level", "Chance of calling a difference that is not there.",
              numericInput("p_alpha", NULL, num1(pw$alpha) %|na|% 0.05, min = 0.001, max = 0.2, step = 0.01, width = "100%"),
              stated("power.alpha", "alpha|significan|p\\s*<"), "0.01 to 0.10; 0.05 is standard."),
    param_row("Target power", "Chance of detecting the difference if it is real.",
              numericInput("p_power", NULL, num1(pw$power %||% pw$target) %|na|% 0.8, min = 0.5, max = 0.99, step = 0.05, width = "100%"),
              stated("power.target", "\\bpower\\b"), "0.70 to 0.95; 0.80 is standard, 0.90 for confirmatory studies.")
  )
}

`%|na|%` <- function(x, y) if (is.null(x) || !length(x) || is.na(x)) y else x
`%|e|%` <- function(x, y) if (is.null(x) || !length(x) || !nzchar(x)) y else x

# the inputs that differ from what Biodes used become fixes; earlier fixes are kept
collect_fix <- function(input, spec, book, fix) {
  set <- function(path, new, old) {
    if (is.null(new) || (length(new) == 1 && (is.na(new) || identical(new, "")))) return()
    if (identical(as.character(new), as.character(old))) return()
    fix[[path]] <<- new
  }
  f <- spec$factors %||% list()
  nf <- list(); changed <- FALSE
  for (i in seq_along(f)) {
    x <- f[[i]]
    if (isTRUE(input[[paste0("f_rm_", i)]])) { changed <- TRUE; next }
    lv <- trimws(strsplit(input[[paste0("f_lv_", i)]] %||% "", ",")[[1]]); lv <- lv[nzchar(lv)]
    old <- unlist(x$levels); if (!length(old) && !is.null(x$n_levels)) old <- paste0(x$name, "_", seq_len(x$n_levels))
    if (length(lv) >= 2 && !identical(lv, as.character(old))) { x$levels <- as.list(lv); x$n_levels <- length(lv); changed <- TRUE }
    nf[[length(nf) + 1]] <- x
  }
  nn <- trimws(input$f_new_name %||% ""); nl <- trimws(strsplit(input$f_new_lv %||% "", ",")[[1]]); nl <- nl[nzchar(nl)]
  if (nzchar(nn) && length(nl) >= 2) { nf[[length(nf) + 1]] <- list(name = nn, levels = as.list(nl), n_levels = length(nl)); changed <- TRUE }
  if (changed) fix$factors <- nf
  # compared with what the inputs showed (the same fallbacks), so an untouched input is never a change
  if (!is.null(input$p_gen)) {
    pop <- spec$population %||% list()
    set("population.generations", as.integer(input$p_gen), num1(pop$generations))
    set("population.lines", as.integer(input$p_lines), num1(pop$lines) %|na|% num1(attr(tryCatch(studyforge::population_plan(spec), error = function(e) NULL), "lines")))
    set("population.start", input$p_start, toupper(str1(pop$start)) %|e|% "F1")
  }
  g0 <- str1(spec$analysis$goals); set("analysis.goals", input$p_goal, if (nzchar(g0)) g0 else "treatment_effect")
  eu <- spec$experimental_unit; eu <- if (is.list(eu)) str1(eu$name %||% eu$unit %||% eu) else str1(eu)
  set("experimental_unit", trimws(input$p_unit %||% ""), eu)
  set("design.reps", as.integer(input$p_reps), num1(spec$design$reps))
  set("design.chosen", input$p_design, attr(book, "design") %||% str1(spec$design$chosen))
  set("primary_outcome.name", trimws(input$p_outcome %||% ""), str1(spec$primary_outcome$name))
  t0 <- str1(spec$primary_outcome$type); set("primary_outcome.type", input$p_type, if (nzchar(t0)) t0 else "continuous")
  pw <- spec$power %||% list()
  set("power.p_reference", input$p_p1, num1(pw$p_reference)); set("power.p_treatment", input$p_p2, num1(pw$p_treatment))
  set("power.minimum_detectable_difference", input$p_mdd, num1(pw$minimum_detectable_difference))
  set("power.residual_sd", input$p_sd, num1(pw$residual_sd))
  set("power.alpha", input$p_alpha, num1(pw$alpha) %|na|% 0.05)
  set("power.target", input$p_power, num1(pw$power %||% pw$target) %|na|% 0.8)
  # a new effect size or power target should resize the study: let the power calculation set the replicates again
  if (any(c("power.p_reference", "power.p_treatment", "power.minimum_detectable_difference", "power.residual_sd",
            "power.alpha", "power.target", "primary_outcome.type", "factors") %in% names(fix)) &&
      identical(as.integer(input$p_reps), as.integer(num1(spec$design$reps)))) fix[["design.reps"]] <- NULL
  if ("analysis.goals" %in% names(fix)) fix[["analysis.goals"]] <- as.list(fix[["analysis.goals"]])
  fix
}

# the design in one plain sentence: the first thing on the page
design_sentence <- function(spec, book) {
  d <- attr(book, "design") %||% "randomized"
  names <- c(rcbd = "A randomized complete block design", crd = "A completely randomized design", factorial = "A factorial design in blocks",
             factorial_crd = "A factorial design without blocks", split = "A split-plot design", alpha = "An alpha-lattice design",
             augmented = "An augmented design", single_group = "One group of units", regression = "A regression design")
  f <- spec$factors %||% list()
  fs <- vapply(f, function(x) sprintf("%s (%s)", x$name, paste(unlist(x$levels) %||% paste(x$n_levels, "levels"), collapse = ", ")), "")
  eu <- spec$experimental_unit; eu <- if (is.list(eu)) str1(eu$name %||% eu$unit %||% eu) else str1(eu)
  nb <- length(unique(book$block %||% 1))
  g <- str1(spec$analysis$goals)
  gl <- names(goal_choices)[match(g, goal_choices)]
  sprintf("%s: %d units%s%s, comparing %s, %s replicate%s each.%s", names[[d]] %||% paste("A", d, "design"), nrow(book),
          if (nb > 1) sprintf(" in %d blocks", nb) else "",
          if (nzchar(eu)) paste0(" (unit: ", eu, ")") else "",
          if (length(fs)) paste(fs, collapse = " x ") else "no treatment",
          spec$design$reps %||% "?", if (identical(as.integer(spec$design$reps %||% 0), 1L)) "" else "s",
          if (!is.na(gl %||% NA)) paste0(" Goal: ", tolower(gl), ".") else "")
}
