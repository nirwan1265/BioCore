# The editable simulation: the values Simitall simulated with, where each came from, its range, and an input.
# Changes are passed to simitall_from_biodes() (effect, residual_sd, interaction_effect, per-simulator params) or
# written into the plan it reads (study_spec.json: baseline mean, attrition), then the data are simulated again.

sim_truth <- function(d) read_json(file.path(d, "sim_truth.json"))

# where Simitall's value came from: you, a default it assumed, the power calculation, or the plan
sim_source <- function(key, label, tr, simfix) {
  if (key %in% names(simfix$args) || key %in% names(simfix$spec)) return("you")
  a <- unlist(tr$assumptions)
  hit <- a[startsWith(a, paste0(label, " ="))]
  if (length(hit)) return(if (grepl("a-priori power", hit[1])) "power" else "simdefault")
  "text"
}

# the planted effects as a table: each factor level's difference from the reference, then interactions
planted_table <- function(d) {
  tr <- sim_truth(d)
  if (is.null(tr)) return(NULL)
  nm <- unlist(tr$columns)
  lab <- function(t) { x <- nm[t]; if (is.na(x)) t else x }
  if (isFALSE(tr$outcome_simulated)) {
    g <- tr$goal_truth
    if (!length(g$features)) return(NULL)
    return(do.call(rbind, lapply(names(g$features), function(k) { f <- g$features[[k]]
      data.frame(data = k, `features changed` = as.character(f$n_features %||% "?"),
                 `changed with` = paste(vapply(unlist(f$term), lab, ""), collapse = " x "),
                 `effect scale` = sub(",.*", "", f$effect_scale %||% ""), check.names = FALSE, stringsAsFactors = FALSE) })))
  }
  rows <- list()
  for (t in names(tr$treatment_effects %||% list())) {
    e <- tr$treatment_effects[[t]]
    for (l in names(e)) rows[[length(rows) + 1]] <- data.frame(factor = lab(t), level = l,
      planted = if (as.numeric(e[[l]]) == 0) "0 (reference)" else sprintf("%+g", round(as.numeric(e[[l]]), 3)), stringsAsFactors = FALSE)
  }
  for (k in names(tr$interaction_effects %||% list())) {
    v <- tr$interaction_effects[[k]]
    rows[[length(rows) + 1]] <- data.frame(factor = paste("interaction", rename_terms(k, nm)), level = "",
      planted = paste(format(unlist(v$size %||% v)), collapse = ", "), stringsAsFactors = FALSE)
  }
  if (!length(rows)) return(NULL)
  do.call(rbind, rows)
}

sim_sentence <- function(d, spec) {
  tr <- sim_truth(d)
  if (is.null(tr)) return("")
  plain <- c(rcbd = "randomized complete block", crd = "completely randomized", factorial = "factorial", factorial_crd = "factorial",
             split = "split-plot", alpha = "alpha-lattice", augmented = "augmented", single_group = "one-group", regression = "regression")
  tr$design <- plain[[tr$design %||% ""]] %||% tr$design
  n <- nrow(as.data.frame(utils::read.csv(file.path(d, "field_layout.csv"))))
  sub <- as.integer(tr$subsamples_per_unit %||% 1)
  design <- tr$design %||% ""
  if (isFALSE(tr$outcome_simulated)) {
    g <- tr$goal_truth; f <- g$features[[1]]
    nm <- unlist(tr$columns); term <- paste(vapply(unlist(f$term), function(t) if (is.na(nm[t])) t else nm[t], ""), collapse = " x ")
    return(sprintf("Simitall simulated %s data for the %d units of the %s design: %s features change with %s (%s).",
                   names(g$features)[1] %||% "assay", n, design, f$n_features %||% "?", term, f$effect_scale %||% "planted effect"))
  }
  sprintf("Simitall simulated %s (%s) for %d units%s of the %s design: the planted treatment effect is %s, on a baseline of %s with noise SD %s%s.",
          gsub("_", " ", tr$outcome %||% "the outcome"), tr$outcome_type %||% "", n, if (sub > 1) sprintf(" x %d subsamples", sub) else "",
          design, format(tr$effect), format(tr$intercept), format(tr$residual_sd),
          if (length(tr$dropped_units)) sprintf("; %d units dropped out", length(tr$dropped_units)) else "")
}

sim_editor_ui <- function(d, spec, simfix) {
  tr <- sim_truth(d)
  if (is.null(tr)) return(NULL)
  rows <- list()
  if (!isFALSE(tr$outcome_simulated)) {
    two <- length(spec$factors %||% list()) >= 2 || length(tr$interaction_effects)
    rows <- list(
      h4(class = "group-h", "The outcome"),
      param_row("Treatment effect", "The true difference Simitall plants between a treatment level and the reference, in the outcome's units.",
                numericInput("s_effect", NULL, as.numeric(tr$effect), width = "100%"), sim_source("effect", "treatment effect", tr, simfix),
                "Set it to the smallest difference you care about to see whether the design finds it."),
      if (two) param_row("Interaction effect", "How much the treatment effect changes across the other factor's levels.",
                         numericInput("s_inter", NULL, num1(unlist(lapply(tr$interaction_effects, function(v) v$size %||% v))[1]) %|na|% 0, width = "100%"),
                         sim_source("interaction_effect", "interaction effect", tr, simfix), "0 means the treatment works the same everywhere."),
      param_row("Noise (residual SD)", "Spread among units treated alike. Larger noise hides the effect.",
                numericInput("s_sd", NULL, as.numeric(tr$residual_sd), min = 0, width = "100%"), sim_source("residual_sd", "residual SD", tr, simfix),
                "From pilot data or a published study; often 5% to 30% of the mean."),
      param_row("Baseline mean", "The average outcome in the reference level.",
                numericInput("s_mu", NULL, as.numeric(tr$intercept), width = "100%"), sim_source("primary_outcome.baseline_mean", "intercept", tr, simfix),
                "In the outcome's units (e.g. 25 g body weight, 8 pups per litter)."),
      param_row("Units lost (attrition)", "Share of units that die, fail or drop out before measurement.",
                numericInput("s_att", NULL, num1(spec$power$attrition) %|na|% 0, min = 0, max = 0.9, step = 0.05, width = "100%"),
                sim_source("power.attrition", "attrition", tr, simfix), "0 to 0.3 is usual; plan extra units to cover it."))
  }
  for (i in seq_along(tr$assays %||% list())) {
    a <- tr$assays[[i]]; sim <- a$simulator %||% ""
    reg <- tryCatch(simitall::simitall_simulator_parameters(sim), error = function(e) NULL)
    ps <- names(a$parameters %||% list())
    one <- function(p) {
      r <- if (!is.null(reg)) reg[reg$argument == p, , drop = FALSE] else NULL
      g <- function(col) if (!is.null(r) && nrow(r) && col %in% names(r) && !is.na(r[[col]][1])) as.character(r[[col]][1]) else ""
      v <- unlist(a$parameters[[p]]); src <- unlist(a$parameter_source[[p]])
      chip <- if (p %in% names(simfix$params[[sim]])) "you" else if (identical(src, "default")) "simdefault" else "text"
      inp <- if (is.numeric(v) && length(v) == 1) numericInput(paste0("sp_", i, "_", p), NULL, v, width = "100%")
             else textInput(paste0("sp_", i, "_", p), NULL, paste(v, collapse = ", "), width = "100%")
      nt <- g("note"); lbl <- if (nzchar(nt)) paste0(toupper(substr(nt, 1, 1)), substring(sub(";.*", "", nt), 2)) else p
      param_row(lbl, paste0("Simitall setting ", p, if (nzchar(g("unit"))) paste0(", in ", g("unit")) else "",
                            if (grepl(";", nt)) paste0(". ", trimws(sub("^[^;]*;", "", nt))) else ""), inp, chip,
                paste(c(if (nzchar(g("range"))) paste("Typical:", g("range")), if (nzchar(g("ask"))) paste("Ask:", g("ask"))), collapse = ". "))
    }
    key <- if (!is.null(reg)) ps[ps %in% reg$argument[nzchar(reg$ask %||% "")]] else character()
    rest <- setdiff(ps, key)
    nice <- a$assay %||% gsub("_", " ", sub("^simulate_", "", sim))
    rows <- c(rows, list(h4(class = "group-h", paste("The", nice, "data")), lapply(key, one),
                         if (length(rest)) tags$details(tags$summary(sprintf("%d more %s settings", length(rest), nice)), lapply(rest, one))))
  }
  tagList(rows)
}

# the inputs that differ from what Simitall used; earlier changes are kept
collect_simfix <- function(input, d, spec, simfix) {
  tr <- sim_truth(d)
  simfix$args <- simfix$args %||% list(); simfix$spec <- simfix$spec %||% list(); simfix$params <- simfix$params %||% list()
  ch <- function(new, old) !is.null(new) && length(new) == 1 && !is.na(new) && !isTRUE(all.equal(as.numeric(new), as.numeric(old)))
  if (!isFALSE(tr$outcome_simulated)) {
    if (ch(input$s_effect, tr$effect)) simfix$args$effect <- input$s_effect
    if (ch(input$s_sd, tr$residual_sd)) simfix$args$residual_sd <- input$s_sd
    iv <- num1(unlist(lapply(tr$interaction_effects, function(v) v$size %||% v))[1]) %|na|% 0
    if (!is.null(input$s_inter) && ch(input$s_inter, iv)) simfix$args$interaction_effect <- input$s_inter
    if (ch(input$s_mu, tr$intercept)) simfix$spec[["primary_outcome.baseline_mean"]] <- input$s_mu
    if (ch(input$s_att, num1(spec$power$attrition) %|na|% 0)) simfix$spec[["power.attrition"]] <- input$s_att
  }
  for (i in seq_along(tr$assays %||% list())) {
    a <- tr$assays[[i]]; sim <- a$simulator %||% ""
    for (p in names(a$parameters %||% list())) {
      new <- input[[paste0("sp_", i, "_", p)]]; old <- unlist(a$parameters[[p]])
      if (is.null(new)) next
      if (is.numeric(old) && length(old) == 1) { if (ch(new, old)) simfix$params[[sim]][[p]] <- new }
      else if (!identical(trimws(as.character(new)), paste(old, collapse = ", "))) simfix$params[[sim]][[p]] <- trimws(strsplit(new, ",")[[1]])
    }
  }
  simfix
}

# plan values Simitall reads from the study folder (baseline mean, attrition): written into study_spec.json
apply_sim_spec <- function(d, edits) {
  if (!length(edits)) return(invisible())
  f <- file.path(d, "study_spec.json")
  s <- jsonlite::read_json(f, simplifyVector = FALSE)
  for (path in names(edits)) {
    k <- strsplit(path, ".", fixed = TRUE)[[1]]
    if (length(k) == 1) s[[k]] <- edits[[path]] else { s[[k[1]]] <- s[[k[1]]] %||% list(); s[[k[1]]][[k[2]]] <- edits[[path]] }
  }
  jsonlite::write_json(s, f, auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
}
