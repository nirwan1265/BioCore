# Helpers for the BioCore app: turn the folder Biodes, Simitall and Bioana share into tables, text and plots.

`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a

read_json_list <- function(f) if (file.exists(f)) jsonlite::fromJSON(f, simplifyVector = FALSE) else NULL

read_json <- function(f) if (file.exists(f)) jsonlite::fromJSON(f, simplifyVector = TRUE) else NULL

# model term names (treatment, treatment2, covariate...) -> the study's own column names
term_names <- function(d) unlist(read_json(file.path(d, "sim_truth.json"))$columns) %||% character()

rename_terms <- function(x, cols) {
  if (!length(cols)) return(x)
  keys <- names(cols)[order(-nchar(names(cols)))]
  one <- function(tok) {                     # "treatment2genotype_2" -> "genotype = genotype_2"; "treatment" -> "water"
    k <- keys[startsWith(tok, keys)][1]
    if (is.na(k)) return(tok)
    rest <- substring(tok, nchar(k) + 1)
    if (nzchar(rest)) paste0(cols[[k]], " = ", rest) else cols[[k]]
  }
  vapply(x, function(s) {
    parts <- strsplit(s, ", ", fixed = TRUE)[[1]]
    paste(vapply(parts, function(p) paste(vapply(strsplit(p, ":", fixed = TRUE)[[1]], one, ""), collapse = " x "), ""), collapse = ", ")
  }, "", USE.NAMES = FALSE)
}

# ---- design ---------------------------------------------------------------------------------------------------

design_facts <- function(spec, book) {
  f <- spec$factors %||% list()
  fac <- vapply(f, function(x) sprintf("%s (%s)", x$name, x$n_levels %||% length(x$levels)), "")
  g <- spec$analysis$goal_terms %||% list()
  g1 <- paste(unlist(spec$analysis$goals), collapse = ", ")
  d <- data.frame(
    item = c("Design", "Experimental units", "Factors", "Replicates", "Model", "Goal", "Organism", "Assay"),
    value = c(attr(book, "design") %||% spec$design$chosen %||% "", nrow(book), paste(fac, collapse = ", "),
              spec$design$reps %||% "", spec$analysis$model %||% "",
              g1, spec$organism %||% "", paste(unlist(spec$assays), collapse = ", ")),
    stringsAsFactors = FALSE)
  d[nzchar(d$value), , drop = FALSE]
}

assumption_table <- function(spec) {
  a <- spec$assumptions %||% list()
  if (!length(a)) return(NULL)
  data.frame(field = names(a), assumed = vapply(a, function(v) paste(unlist(v), collapse = "; "), ""), row.names = NULL,
             stringsAsFactors = FALSE)
}

layout_plot <- function(book, spec, seed) {
  b <- as.data.frame(book)
  b$block <- as.integer(b$block %||% 1L)
  trt <- intersect(vapply(spec$factors %||% list(), function(f) f$name, ""), names(b))
  b$group <- if (length(trt)) do.call(paste, c(b[trt], sep = " / ")) else "unit"
  b$pos <- stats::ave(seq_len(nrow(b)), b$block, FUN = seq_along)
  per <- max(b$pos)
  wide <- per > 24 && length(unique(b$block)) <= 36       # big blocks: each block its own panel, wrapped into a grid
  if (wide) { w <- ceiling(sqrt(per * 2)); b$x <- (b$pos - 1) %% w + 1; b$y <- (b$pos - 1) %/% w + 1 }
  else { b$x <- b$pos; b$y <- factor(b$block, levels = rev(sort(unique(b$block)))) }                     # small blocks: one row per block, like a field map
  many <- length(unique(b$group)) > 12
  nb <- length(unique(b$block))
  p <- ggplot2::ggplot(b, ggplot2::aes(x = x, y = y)) +
    ggplot2::geom_tile(ggplot2::aes(fill = if (many) as.integer(factor(group)) else group), colour = "white", linewidth = 0.3) +
    ggplot2::labs(x = NULL, y = NULL, fill = if (many) NULL else paste(trt, collapse = " / "),
                  subtitle = sprintf("%s: %d units in %d blocks, seed %s%s", attr(book, "design") %||% "", nrow(b), nb, seed,
                                     if (many) sprintf("; colour = one of %d treatment combinations", length(unique(b$group))) else "")) +
    ggplot2::theme_minimal(base_size = 12) +
    ggplot2::theme(panel.grid = ggplot2::element_blank(), axis.text = ggplot2::element_blank(),
                   legend.position = if (many) "none" else "bottom")
  if (wide) p <- p + ggplot2::scale_y_reverse()
  if (wide && nb > 1) p <- p + ggplot2::facet_wrap(~ factor(paste("block", block), levels = paste("block", sort(unique(block)))), ncol = min(nb, 3), scales = "free")
  if (!wide) p <- p + ggplot2::labs(y = "block") + ggplot2::theme(axis.text.y = if (nb <= 30) ggplot2::element_text() else ggplot2::element_blank())
  if (many) p <- p + ggplot2::scale_fill_viridis_c()
  p
}

# ---- simulation ------------------------------------------------------------------------------------------------

sim_data <- function(d) {
  m <- utils::read.delim(file.path(d, "sample_metadata_template.tsv"), check.names = FALSE)
  cnt <- file.path(d, "counts.tsv")
  k <- if (file.exists(cnt)) utils::read.delim(cnt, check.names = FALSE, row.names = 1)
  list(meta = m, counts = k)
}

truth_lines <- function(d) {
  tr <- read_json(file.path(d, "sim_truth.json"))
  if (is.null(tr)) return("No sim_truth.json in the folder.")
  nm <- unlist(tr$columns)
  lab <- function(t) { t <- unlist(t); if (!length(t)) return(""); x <- nm[t]; x[is.na(x)] <- t[is.na(x)]; paste(x, collapse = " x ") }
  num <- function(v) format(round(as.numeric(v), 2), trim = TRUE)
  out <- character()
  if (isFALSE(tr$outcome_simulated)) {
    g <- tr$goal_truth
    out <- c(out, paste0("Goal: ", g$goal %||% "", if (nzchar(lab(g$terms))) paste0(" of ", lab(g$terms)), " (", g$definition %||% "", ")"),
             "No phenotype was simulated (assay-only study): the goal is planted in the assay data.")
    for (k in names(g$features %||% list())) {
      f <- g$features[[k]]
      out <- c(out, sprintf("  %s: %s features change with %s (%s); truth in %s", k, f$n_features %||% "?", lab(f$term), f$effect_scale %||% "", f$file %||% ""),
               if (!is.null(f$planted_by)) paste0("    planted by ", f$planted_by))
    }
    if (!length(g$features) && !is.null(g$outcome_note)) out <- c(out, paste0("Simitall: ", g$outcome_note))
    return(out)
  }
  g <- tr$goal_truth
  if (!is.null(g)) {
    out <- c(out, paste0("Goal: ", g$goal, if (nzchar(lab(g$terms))) paste0(" of ", lab(g$terms)), " (", g$definition, ")"))
    if (identical(tr$outcome_type, "survival")) {
      om <- tr$outcome_model
      out <- c(out, paste0("Planted: hazard ratio ", om$hazard_ratio,
                           if (!is.null(om$change_time)) paste0(" starting at time ", round(om$change_time, 1)),
                           "; median time ", round(om$median_time, 1), ", follow-up ", om$follow_up))
    } else out <- c(out, paste0("Planted: size ", g$size, " on the ", g$scale, " scale"))
  }
  if (!identical(tr$outcome_type, "survival"))
    out <- c(out, paste0("Outcome: ", tr$outcome, ", mean ", tr$intercept, ", residual SD ", tr$residual_sd))
  labs_all <- c(vapply(names(tr$treatment_effects), lab, ""), vapply(names(tr$interaction_effects), function(t) lab(strsplit(t, ":")[[1]]), ""))
  wd <- -(max(c(10, nchar(labs_all))) + 2)
  te <- tr$treatment_effects
  for (ak in setdiff(names(tr$adjustment_effects), names(te))) te[[ak]] <- tr$adjustment_effects[[ak]]
  if (length(te)) out <- c(out, "", "Effects per factor (difference from the first level):")
  for (t in names(te)) {
    v <- unlist(te[[t]]); if (!length(v)) next
    out <- c(out, paste0("  ", formatC(lab(t), width = wd),
                         if (length(v) <= 4) paste0(names(v), " ", ifelse(v > 0, "+", ""), num(v), collapse = ", ")
                         else paste0(length(v), " levels, effects ", num(min(v)), " to +", num(max(v)))))
  }
  if (length(tr$interaction_effects)) out <- c(out, "Interactions:")
  for (t in names(tr$interaction_effects)) {
    ie <- tr$interaction_effects[[t]]
    out <- c(out, paste0("  ", formatC(lab(strsplit(t, ":")[[1]]), width = wd), gsub("_", "-", ie$pattern), ", size ", ie$size))
  }
  q <- file.path(d, "genetic_truth", "qtn_truth.tsv")
  if (file.exists(q)) out <- c(out, "", sprintf("Planted QTNs: %d (genetic_truth/qtn_truth.tsv)", nrow(utils::read.delim(q))))
  a <- unlist(tr$assumptions)
  if (length(a)) out <- c(out, "", "Values Simitall assumed because the text did not give them:",
                          paste0("  - ", ifelse(nchar(a) > 120, paste0(substr(a, 1, 117), "..."), a)))
  out
}

sim_plot <- function(d) {
  x <- sim_data(d); m <- x$meta
  tr <- read_json(file.path(d, "sim_truth.json"))
  cols <- unlist(tr$columns)
  fac <- setdiff(intersect(unname(cols), names(m)), c("block", "rep", "plot", "row", "col"))
  few <- fac[vapply(fac, function(f) length(unique(m[[f]])) <= 6, logical(1))]
  if (!is.null(x$counts)) {
    l <- log2(as.matrix(x$counts) + 1)
    df <- data.frame(sample = rep(colnames(l), each = nrow(l)), value = as.vector(l))
    return(ggplot2::ggplot(df, ggplot2::aes(sample, value)) + ggplot2::geom_boxplot(fill = "#cfe3d8", outlier.size = 0.3) +
             ggplot2::labs(x = NULL, y = "log2(count + 1)", title = sprintf("RNA-seq counts: %d genes x %d samples", nrow(l), ncol(l))) +
             ggplot2::theme_minimal(base_size = 13) + ggplot2::theme(axis.text.x = ggplot2::element_text(angle = 90, size = 7)))
  }
  y <- m$primary_outcome
  if (identical(tr$outcome_type, "survival") && "event" %in% names(m)) {
    g <- if (length(few)) interaction(m[few], sep = " / ") else factor("all")
    tt <- sort(unique(y))
    df <- do.call(rbind, lapply(levels(g), function(l) {
      s <- m[g == l, ]; data.frame(group = l, time = tt, share = vapply(tt, function(v) mean(s$event == 1 & s$primary_outcome <= v), 0))
    }))
    return(ggplot2::ggplot(df, ggplot2::aes(time, share, colour = group)) + ggplot2::geom_step(linewidth = 1) +
             ggplot2::labs(y = "share with the event", title = "Simulated time to event", colour = NULL) +
             ggplot2::theme_minimal(base_size = 13))
  }
  if (!is.numeric(y)) return(NULL)
  if (length(few)) {
    m$x <- factor(m[[few[1]]]); m$fill <- if (length(few) >= 2) factor(m[[few[2]]]) else m$x
    return(ggplot2::ggplot(m, ggplot2::aes(x, primary_outcome, fill = fill)) + ggplot2::geom_boxplot() +
             ggplot2::scale_fill_brewer(palette = "Greens") +
             ggplot2::labs(x = few[1], y = tr$outcome, fill = if (length(few) >= 2) few[2] else NULL, title = "Simulated outcome by group") +
             ggplot2::theme_minimal(base_size = 13) + ggplot2::theme(legend.position = "bottom"))
  }
  ggplot2::ggplot(m, ggplot2::aes(primary_outcome)) + ggplot2::geom_histogram(bins = 30, fill = "#9cc5ae", colour = "white") +
    ggplot2::labs(x = tr$outcome, title = "Simulated outcome") + ggplot2::theme_minimal(base_size = 13)
}

# ---- analysis --------------------------------------------------------------------------------------------------

yesno <- function(x) if (isTRUE(x)) "yes" else if (identical(x, FALSE)) "no" else "-"
pct <- function(x) if (is.null(x) || is.na(x)) "-" else sprintf("%.0f%%", 100 * x)
r2 <- function(x) if (is.null(x) || is.na(x)) "-" else format(round(x, 2), nsmall = 2)

# one row per data set: what ran and whether the planted goal came back
recovery_summary <- function(res, d) {
  cols <- term_names(d)
  an <- res$summary$analyses
  rows <- lapply(names(an), function(id) {
    s <- an[[id]]; gr <- s$goal_recovery; rc <- s$recovery
    eng <- s$engine
    engine <- paste0(eng$package %||% "", if (!is.null(eng$engine)) paste0(" (", eng$engine, ")"))
    fallback <- identical(eng$engine, "bioana_native")
    found <- if (!is.null(gr$tpr)) sprintf("%d of %d goal features found (TPR %s), false-call rate %s, estimate r = %s",
                                         gr$found %||% 0L, gr$n_goal_features %||% 0L, pct(gr$tpr), pct(gr$false_call_rate), r2(gr$estimate_cor))
             else if (!is.null(rc$qtn)) sprintf("%d of %d planted QTNs found (TPR %s), FDR %s, effect r = %s",
                                               rc$true_positives %||% 0L, rc$qtn %||% 0L, pct(rc$tpr), pct(rc$fdr), r2(rc$estimate_cor))
             else if (!is.null(gr$p)) sprintf("goal test p = %s: %s", format(signif(gr$p, 2)), if (isTRUE(gr$detected)) "detected" else "not detected at alpha")
             else if (!is.null(s$significant)) paste("no goal stated in the text; significant features per contrast:",
                                                     paste(names(unlist(s$significant)), unlist(s$significant), sep = " ", collapse = ", "))
             else ""
    goal <- if (!is.null(gr$goal)) paste0(gr$goal, if (length(unlist(gr$tested_terms))) paste0(" (", rename_terms(paste(unlist(gr$tested_terms), collapse = ", "), cols), ")")) else ""
    data.frame(data = id, method = s$method %||% "", engine = paste0(engine, if (fallback) " [Bioana's own code: citable package not installed]"),
               goal = goal, recovered = found, stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

recovery_table <- function(res, d) {
  cols <- term_names(d)
  out <- list()
  for (id in names(res$recovery)) {
    r <- res$recovery[[id]]
    if (is.null(r) || !NROW(r)) next
    if ("term" %in% names(r)) r$term <- rename_terms(r$term, cols)
    num <- vapply(r, is.numeric, logical(1)); r[num] <- lapply(r[num], function(v) signif(v, 3))
    out[[id]] <- r
  }
  out
}

recovery_plot <- function(res, d) {
  rt <- recovery_table(res, d)
  df <- do.call(rbind, lapply(names(rt), function(id) {
    r <- rt[[id]]
    est <- intersect(c("estimate"), names(r)); tru <- intersect(c("true", "effect"), names(r))
    if (!length(est) || !length(tru)) return(NULL)
    data.frame(data = id, true = as.numeric(r[[tru[1]]]), estimate = as.numeric(r[[est[1]]]))
  }))
  if (is.null(df) || !nrow(df)) return(NULL)
  df <- df[is.finite(df$true) & is.finite(df$estimate), ]
  ggplot2::ggplot(df, ggplot2::aes(true, estimate, colour = data)) +
    ggplot2::geom_abline(slope = 1, intercept = 0, linetype = 2, colour = "grey50") +
    ggplot2::geom_point(size = 2.4, alpha = 0.8) +
    ggplot2::labs(x = "planted by Simitall", y = "estimated by Bioana", colour = NULL,
                  title = "Planted vs recovered effects (dashed line = perfect recovery)") +
    ggplot2::theme_minimal(base_size = 13) + ggplot2::theme(legend.position = if (length(unique(df$data)) > 1) "right" else "none")
}
