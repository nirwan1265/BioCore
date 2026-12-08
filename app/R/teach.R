# What the app shows to teach the design: every planned value, where it came from, and the other options.

src_label <- function(field, spec) {
  a <- spec$assumptions[[field]]
  if (is.null(a)) return("your text")
  a <- paste(unlist(a), collapse = "; ")
  if (grepl("published", a)) "published studies (Biodes archive)" else if (grepl("power", a)) "power calculation" else "Biodes default (rules)"
}

fmt_num <- function(x, d = 1) if (is.null(x) || !length(x) || is.na(x)) "?" else format(round(as.numeric(x), d), trim = TRUE)

# residual degrees of freedom of the fixed part of the model on this layout
resid_df <- function(book, model) {
  if (is.null(model) || !nzchar(model)) return(NA_integer_)
  rhs <- trimws(strsplit(model, "~", fixed = TRUE)[[1]][2])
  terms <- trimws(strsplit(gsub("\\([^)]*\\|[^)]*\\)", "", rhs), "+", fixed = TRUE)[[1]])
  terms <- terms[nzchar(terms)]
  vars <- unique(unlist(strsplit(terms, "[*:]")))
  vars <- trimws(vars)
  if (!length(vars) || !all(vars %in% names(book))) return(NA_integer_)
  b <- as.data.frame(book)[vars]; b[] <- lapply(b, factor)
  X <- tryCatch(stats::model.matrix(stats::as.formula(paste("~", paste(terms, collapse = " + "))), b), error = function(e) NULL)
  if (is.null(X)) return(NA_integer_)
  as.integer(nrow(X) - qr(X)$rank)
}

plan_table <- function(a, spec, book) {
  pr <- a$practice$summary
  has_pr <- is.data.frame(pr) && nrow(pr) > 0
  f <- spec$factors %||% list()
  rows <- list()
  add <- function(parameter, value, source, options) rows[[length(rows) + 1]] <<- data.frame(parameter = parameter, planned = value, from = source, options = options, stringsAsFactors = FALSE)
  add("Organism / system / assay", paste(c(spec$organism, spec$system, paste(unlist(spec$assays), collapse = ", ")), collapse = " / "), "your text",
      "Say the tissue and developmental stage too: they change the published practice Biodes compares against.")
  for (x in f) {
    lv <- unlist(x$levels)
    if (!length(lv) && !is.null(x$n_levels)) lv <- paste0(x$name, "_", seq_len(x$n_levels))
    default_names <- length(lv) && all(grepl(paste0("^", x$name, "_[0-9]+$"), lv))
    add(paste("Factor:", x$name), paste0(x$n_levels %||% length(lv), " levels: ", paste(lv, collapse = ", ")),
        if (default_names) "Biodes default names" else "your text",
        if (default_names) sprintf("Name the levels (e.g. 'control and low %s', or the doses with units); the first level is the reference every comparison is made against.", x$name)
        else "The first level is the reference; every comparison is made against it.")
  }
  df <- resid_df(book, spec$analysis$model)
  reps <- spec$design$reps
  add("Replicates per level", fmt_num(reps, 0), src_label("design.reps", spec),
      paste0(if (has_pr) sprintf("Published %s in %s: median %s (middle half %s to %s) of %s studies; %s%% used 6 or more. ",
                                pr$technique, pr$organism, fmt_num(pr$reps_median, 0), fmt_num(pr$reps_q25, 0), fmt_num(pr$reps_q75, 0),
                                pr$n_with_reps, fmt_num(100 * pr$share_reps_ge6, 0)) else "",
             if (!is.na(df)) sprintf("With this layout the model has %d residual degree%s of freedom%s. ", df, if (df == 1) "" else "s",
                                     if (df < 6) ": too few to estimate the noise well, so tests have little power" else "") else "",
             "Use the Replicates tab to see what each extra replicate buys."))
  eu <- spec$experimental_unit
  eu <- if (is.list(eu)) eu$name %||% eu$unit %||% paste(unlist(eu), collapse = " ") else eu
  add("Experimental unit", eu %||% "one plant / pot", if (is.null(spec$experimental_unit)) "Biodes default" else "your text",
      "The unit is what the treatment is applied to independently. Several leaves or plants from one pot are subsamples, not replicates.")
  cands <- unlist(spec$design$candidates)
  add("Design", attr(book, "design") %||% spec$design$chosen %||% "", "Biodes (from the system and factors)",
      if (length(cands) > 1) paste0("Other designs Biodes considered: ", paste(setdiff(cands, attr(book, "design")), collapse = ", "),
                                    ". A row-column design also blocks gradients across the bench in both directions.") else "")
  add("Blocks", fmt_num(length(unique(book$block %||% 1)), 0), "Biodes (one complete replicate per block)",
      "In a greenhouse a block is a bench or a bench section; keep each block within one environment and record bench, row and column.")
  add("Model", spec$analysis$model %||% "", "Biodes (matches the design)", "Each term in the model is a source of variation the layout lets you estimate.")
  g <- paste(unlist(spec$analysis$goals), collapse = ", ")
  im <- spec$analysis$intent
  gsrc <- if (!is.null(im)) {
    ev <- unique(unlist(lapply(im$goal_terms %||% list(), function(t) t$evidence)))
    fs <- unlist(lapply(im$goal_terms %||% list(), function(t) paste0(t$factor, " (", t$role, ")")))
    paste0("Biodes intent model, ", im$evidence_status %||% "", if (length(fs)) paste0(": ", paste(fs, collapse = " x ")) else "",
           if (length(ev)) paste0(" from \"", paste(ev, collapse = "\", \""), "\"") else "",
           if (identical(im$analysis_goal, "none_stated")) " (no goal stated; Biodes default)" else "")
  } else if (nzchar(g) && is.null(spec$assumptions[["analysis.goals"]])) "your text (rules)" else "Biodes default (the question did not say which comparison)"
  add("Goal (the test that answers the question)", if (nzchar(g)) g else "treatment_effect", gsrc,
      "Say what you want to know, e.g. 'which peaks change under low nitrogen' (treatment effect) or 'whether the nitrogen response differs between genotypes' (interaction).")
  if (has_pr && !is.na(pr$mreads_median))
    add("Sequencing depth", sprintf("%s M reads per library (published median)", fmt_num(pr$mreads_median)), "published studies (Biodes archive)",
        sprintf("Middle half %s to %s M. Common instruments: %s. Common kits: %s.", fmt_num(pr$mreads_q25), fmt_num(pr$mreads_q75), pr$top_instruments_recent %||% "", pr$top_kits %||% ""))
  add("Randomization seed", as.character(spec$design$randomization_seed %||% ""), "app setting", "Same seed, same layout: write it in your methods.")
  do.call(rbind, rows)
}

hazard_table <- function(a) {
  h <- a$hazards %||% list()
  if (!length(h)) return(NULL)
  do.call(rbind, lapply(h, function(x) data.frame(risk = x$hazard %||% "", what_to_do = paste(unlist(x$mitigation), collapse = "; "),
                                                  record = paste(unlist(x$record), collapse = ", "), source = x$source %||% "", stringsAsFactors = FALSE)))
}

question_list <- function(a) unique(c(unlist(a$questions), unlist(a$all_questions)))

# ---- simulation: data sets and parameters -----------------------------------------------------------------------

datasets <- function(d, assays_only = FALSE) {
  m <- read_json_list(file.path(d, "data_manifest.json"))
  x <- m$data %||% list()
  if (assays_only) x <- Filter(function(z) !identical(z$data_type, "outcome") && !is.null(z$files$counts), x)
  x
}

read_truth <- function(d, ds) {
  tf <- file.path(d, ds$truth$file %||% "")
  if (!is_file(tf)) return(NULL)
  t <- utils::read.delim(tf, check.names = FALSE)
  names(t)[names(t) %in% c("peak_id", "gene_id", "site_id", "region_id")] <- "feature_id"
  ec <- intersect(c("effect", "effect_log2", "log2fc", "lfc"), names(t))[1]
  if (is.na(ec) || !"feature_id" %in% names(t)) return(NULL)
  t$effect <- suppressWarnings(as.numeric(t[[ec]]))
  t[is.finite(t$effect), , drop = FALSE]
}

is_file <- function(f) length(f) == 1 && !is.na(f) && file.exists(f) && !dir.exists(f)

read_long_counts <- function(d, ds) {
  if (is.null(ds$files$counts)) return(NULL)
  f <- file.path(d, ds$files$counts)
  if (!is_file(f)) return(NULL)
  x <- utils::read.delim(f, check.names = FALSE)
  names(x)[names(x) %in% c("peak_id", "gene_id", "site_id", "region_id")] <- "feature_id"
  if (!all(c("feature_id", "library_id", "count") %in% names(x))) {        # wide: features x samples
    id <- names(x)[1]
    if (!is.numeric(x[[id]])) { rownames(x) <- x[[id]]; x[[id]] <- NULL }
    if (!all(vapply(x, is.numeric, logical(1)))) return(NULL)
    meta <- tryCatch(utils::read.delim(file.path(d, "sample_metadata_template.tsv"), check.names = FALSE), error = function(e) NULL)
    tr <- read_json(file.path(d, "sim_truth.json")); fac <- unname(unlist(tr$columns)); fac <- fac[fac %in% names(meta)]
    cond <- if (!is.null(meta) && length(fac) && "sample_id" %in% names(meta)) do.call(paste, c(meta[match(names(x), meta$sample_id), fac, drop = FALSE], sep = " / ")) else rep("all", ncol(x))
    x <- data.frame(feature_id = rep(rownames(x), ncol(x)), library_id = rep(names(x), each = nrow(x)),
                    condition = rep(cond, each = nrow(x)), count = unlist(x, use.names = FALSE))
  }
  x
}

mreads <- function(x) if (is.null(x)) "?" else paste0(format(round(as.numeric(x) / 1e6, 1), nsmall = 1), " M")

# the sim_truth.json assay record that wrote this data set
assay_record <- function(d, ds) {
  tr <- read_json_list(file.path(d, "sim_truth.json"))
  a <- tr$assays %||% list()
  k <- names(a)[names(a) == ds$id | sub("^assay_", "", names(a)) == ds$id | names(a) == ds$assay]
  if (length(k)) a[[k[1]]] else list()
}

dataset_lines <- function(d, ds) {
  out <- sprintf("%s: %s (%s)", ds$id, ds$assay %||% "", ds$data_type %||% "")
  out <- c(out, paste0("  files: ", paste(unlist(ds$files), collapse = ", ")))
  x <- read_long_counts(d, ds)
  if (!is.null(x) && all(c("feature_id", "library_id") %in% names(x)))
    out <- c(out, sprintf("  %d features x %d libraries", length(unique(x$feature_id)), length(unique(x$library_id))))
  dp <- assay_record(d, ds)$depth
  if (!is.null(dp$simulated))
    out <- c(out, sprintf("  depth: simulated %s %s; real %s studies of %s: median %s (middle half %s to %s, %s designs), so scaled x%s for speed",
                          format(dp$simulated, big.mark = ","), dp$simulated_unit %||% "reads per library", dp$technique %||% "", dp$organism %||% "",
                          mreads(dp$real_median_reads_per_library), mreads(dp$real_iqr_reads[[1]]), mreads(dp$real_iqr_reads[[2]]),
                          dp$real_n_designs %||% "?", dp$scale_factor %||% "?"))
  t <- read_truth(d, ds)
  if (!is.null(t) && nrow(t))
    out <- c(out, sprintf("  planted: %d features change with %s (true log2 effects %s to %s)", length(unique(t$feature_id)), rename_terms(ds$truth$term %||% "the treatment", term_names(d)),
                          fmt_num(min(t$effect), 2), fmt_num(max(t$effect), 2)))
  out
}

dataset_plot <- function(d, ds) {
  x <- read_long_counts(d, ds)
  if (is.null(x) || !all(c("feature_id", "library_id", "count") %in% names(x))) return(NULL)
  if ("assay" %in% names(x)) x <- x[x$assay %in% c("chip", "ip", unique(x$assay)[1]), ]
  x$condition <- x$condition %||% "all"
  pal <- if (length(unique(x$condition)) <= 9) ggplot2::scale_fill_brewer(palette = "Greens") else ggplot2::scale_fill_hue()
  ggplot2::ggplot(x, ggplot2::aes(library_id, log2(count + 1), fill = condition)) + ggplot2::geom_boxplot(outlier.size = 0.4) +
    pal +
    ggplot2::labs(x = NULL, y = "log2(reads + 1) per feature", fill = NULL,
                  title = sprintf("Simulated %s: reads per feature in each library", ds$assay %||% ds$id)) +
    ggplot2::theme_minimal(base_size = 12) + ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 30, hjust = 1, size = 8), legend.position = "bottom")
}

qc_table <- function(d, ds) {
  if (is.null(ds$files$counts)) return(NULL)
  dirn <- dirname(file.path(d, ds$files$counts))
  f <- list.files(dirn, "\\.qc\\.tsv$", full.names = TRUE)
  if (!length(f)) return(NULL)
  q <- utils::read.delim(f[1], check.names = FALSE)
  num <- vapply(q, is.numeric, logical(1)); q[num] <- lapply(q[num], function(v) signif(v, 3))
  q
}

sim_param_table <- function(d) {
  tr <- read_json_list(file.path(d, "sim_truth.json"))
  rows <- list()
  add <- function(...) rows[[length(rows) + 1]] <<- data.frame(..., stringsAsFactors = FALSE)
  for (k in names(tr$assumptions %||% list()))
    add(simulator = "outcome", parameter = k, value = "", unit = "", status = "used", set_from = paste(unlist(tr$assumptions[[k]]), collapse = "; "),
        typical_range = "", literature = "", what_to_ask = "")
  for (a in tr$assays %||% list()) {
    sim <- a$simulator %||% ""
    reg <- tryCatch(simitall::simitall_simulator_parameters(sim), error = function(e) NULL)
    used <- names(a$parameters %||% list())
    for (p in used) {
      r <- if (!is.null(reg)) reg[reg$argument == p, , drop = FALSE] else NULL
      g <- function(col) if (!is.null(r) && nrow(r) && col %in% names(r)) as.character(r[[col]][1]) else ""
      add(simulator = sim, parameter = p, value = paste(unlist(a$parameters[[p]]), collapse = ", "), unit = g("unit"), status = "used",
          set_from = paste(unlist(a$parameter_source[[p]]), collapse = "; "), typical_range = g("range"), literature = g("source"), what_to_ask = g("ask"))
    }
    if (!is.null(reg)) for (i in which(!reg$argument %in% used))
      add(simulator = sim, parameter = reg$argument[i], value = as.character(reg$bridge_value[i] %||% reg$function_default[i]), unit = reg$unit[i] %||% "",
          status = "available", set_from = "not set (simulator default)", typical_range = reg$range[i] %||% "", literature = reg$source[i] %||% "", what_to_ask = reg$ask[i] %||% "")
  }
  if (!length(rows)) return(NULL)
  x <- do.call(rbind, rows); x[is.na(x)] <- ""
  x
}

# ---- analysis: one row per data set, read the same way for every data type --------------------------------------

recovery_rows <- function(res, d) {
  cols <- term_names(d)
  an <- res$summary$analyses
  do.call(rbind, lapply(names(an), function(id) {
    s <- an[[id]]; gr <- s$goal_recovery; g <- s$goal
    eng <- s$engine
    engine <- paste0(eng$package %||% "", if (!is.null(eng$engine)) paste0(" (", eng$engine, ")"),
                     if (identical(eng$engine, "bioana_native")) " - Bioana's own code; the citable package was not installed" else "")
    goal_id <- gr$goal %||% g$id %||% ""
    tested <- unlist(gr$tested_terms %||% g$tested_terms)
    goal <- paste0(goal_id, if (length(tested)) paste0(" of ", rename_terms(paste(tested, collapse = ", "), cols)),
                   if (isTRUE(g$assumed_by_biodes)) " (assumed: the question did not say which comparison)" else "")
    rec <- character()
    if (!is.null(gr$tpr)) rec <- sprintf("%d of %d goal features found (TPR %s), false-call rate %s, estimate r = %s",
                                         gr$found %||% 0L, gr$n_goal_features %||% 0L, pct(gr$tpr), pct(gr$false_call_rate), r2(gr$estimate_cor))
    else if (!is.null(s$recovery$qtn)) rec <- sprintf("%d of %d planted QTNs found (TPR %s), FDR %s, effect r = %s",
                                                     s$recovery$true_positives %||% 0L, s$recovery$qtn %||% 0L, pct(s$recovery$tpr), pct(s$recovery$fdr), r2(s$recovery$estimate_cor))
    else if (length(s$recovery) && is.list(s$recovery[[1]]) && !is.null(s$recovery[[1]]$tpr))
      rec <- vapply(s$recovery, function(r) sprintf("%s: called %d, %d of %d planted changes found (TPR %s), FDR %s, direction right %s, effect r = %s",
                                                    rename_terms(r$contrast %||% "", cols), r$called %||% 0L, r$true_positives %||% 0L, r$true_changes %||% 0L,
                                                    pct(r$tpr), pct(r$fdr), pct(r$sign_agreement), r2(r$estimate_cor)), "")
    else if (!is.null(gr$p)) rec <- sprintf("goal test p = %s: %s", format(signif(gr$p, 2)), if (isTRUE(gr$detected)) "detected" else "not detected at alpha")
    warn <- unlist(s$warnings)
    if (!length(warn) && !is.null(s$residual_df) && s$residual_df < 6) warn <- sprintf("only %d residual degree(s) of freedom: add replicates", s$residual_df)
    data.frame(data = id, method = s$method %||% "", engine = engine, goal = goal, recovered = paste(rec, collapse = " | "),
               warnings = paste(warn, collapse = "; "), stringsAsFactors = FALSE)
  }))
}

analysis_param_table <- function(res, id) {
  p <- res$summary$analyses[[id]]$parameters
  if (!length(p)) return(NULL)
  x <- do.call(rbind, lapply(p, function(z) data.frame(parameter = z$parameter %||% "", value = as.character(z$value %||% ""), set_from = z$source %||% "",
                                                        alternatives = z$alternatives %||% "", note = z$note %||% "", stringsAsFactors = FALSE)))
  x[is.na(x)] <- ""
  x
}

feature_plot <- function(res, d, id) {
  r <- res$results[[id]]
  ds <- Filter(function(x) identical(x$id, id), datasets(d))
  t <- if (length(ds)) read_truth(d, ds[[1]])
  if (!is.data.frame(r) || !all(c("feature_id", "estimate", "padj") %in% names(r)) || is.null(t)) return(NULL)
  if ("contrast" %in% names(r)) r <- r[r$contrast == r$contrast[1], , drop = FALSE]     # first contrast
  if ("condition" %in% names(t) && "contrast" %in% names(r)) { tt <- t[vapply(t$condition, function(cn) grepl(cn, r$contrast[1], fixed = TRUE), logical(1)), ]; if (nrow(tt)) t <- tt }
  r$true <- t$effect[match(r$feature_id, t$feature_id)]; r$true[is.na(r$true)] <- 0
  r$status <- ifelse(r$true != 0 & r$padj < 0.05, "planted, found", ifelse(r$true != 0, "planted, missed", ifelse(r$padj < 0.05, "false call", "no change")))
  ggplot2::ggplot(r, ggplot2::aes(true, estimate, colour = status)) +
    ggplot2::geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey50") +
    ggplot2::geom_jitter(width = 0.03, height = 0, size = 1.8, alpha = 0.8) +
    ggplot2::scale_colour_manual(values = c("planted, found" = "#2B4C7E", "planted, missed" = "#e0a030", "false call" = "#c0392b", "no change" = "grey70")) +
    ggplot2::labs(x = "planted log2 change (Simitall)", y = "estimated log2 change (Bioana)", colour = NULL,
                  title = sprintf("%s, %s: every feature, planted vs estimated (adjusted p < 0.05 = called)", id, rename_terms(r$contrast[1] %||% "", term_names(d)))) +
    ggplot2::theme_minimal(base_size = 12) + ggplot2::theme(legend.position = "bottom", legend.direction = "vertical")
}

sweep_plot <- function(p) {
  df <- as.data.frame(unclass(p)[c("reps", "factor", "term", "power", "mc_se", "goal_term")])
  df$label <- ifelse(df$goal_term, paste0("GOAL ", df$term), df$term)
  ggplot2::ggplot(df, ggplot2::aes(reps, power, colour = label)) +
    ggplot2::geom_hline(yintercept = attr(p, "target") %||% 0.8, linetype = 2, colour = "grey50") +
    ggplot2::geom_line(linewidth = 1) + ggplot2::geom_point(size = 2.5) +
    ggplot2::geom_errorbar(ggplot2::aes(ymin = pmax(0, power - mc_se), ymax = pmin(1, power + mc_se)), width = 0.15, alpha = 0.5) +
    ggplot2::scale_y_continuous(limits = c(0, 1)) +
    ggplot2::labs(x = "replicates per level", y = "power", colour = NULL,
                  title = "What each extra replicate buys", subtitle = "power = share of simulated experiments in which Bioana detects it; dashed line = 80%") +
    ggplot2::theme_minimal(base_size = 12) + ggplot2::theme(legend.position = "bottom", legend.direction = "vertical")
}
