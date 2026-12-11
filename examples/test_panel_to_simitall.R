# A second route through the suite, chosen to exercise what the first one does not.
#
#   Rscript examples/test_panel_to_simitall.R
#
# test_route_to_simitall.R runs a two-factor RIL experiment: outcome_continuous + genetics_cross + assay_rnaseq.
# This one is a plain diversity-panel GWAS, which differs in four ways that are each untested:
#
#   * genetics_panel instead of genetics_cross  -- the route our techniques.tsv maps diversity_panel onto, never run
#   * the genotype factor is called "accession" -- a different name in simitall's genotype_pattern
#   * one factor, not two                       -- layout_from_spec should leave the design alone, so design_fit
#                                                  should stay silent. The RIL case flags fixed_line_interaction;
#                                                  a panel with no treatment has no interaction to flag, and a
#                                                  flag here would be a false positive worth knowing about.
#   * a primary outcome that is a real quantity -- "days to anthesis", not the clipped sentence the v4 cards give,
#                                                  so this shows what the pipeline looks like once the re-card lands
library(studyforge); library(simitall)

`%||%` <- function(a, b) if (is.null(a)) b else a

question <- "I want to map flowering time in a maize diversity panel"

fix <- list(
  "design.chosen"        = "rcbd",
  "design.reps"          = 2L,
  "experimental_unit"    = "plot",
  "measurement_unit"     = "plot",
  "primary_outcome.name" = "days to anthesis",
  "organism"             = "maize",
  assays                 = c("gwas", "gbs"),
  factors                = list(list(name = "accession", n_levels = 300L))
)

a <- studyforge_ask(question, fix = fix)
spec <- a$spec
cat("\n--- what Biodes made of it ---\n")
cat("design      :", spec$design$chosen, "| reps:", spec$design$reps, "\n")
cat("unit        :", spec$experimental_unit, "| organism:", spec$organism %||% "(NOT SET)", "\n")
cat("outcome     :", spec$primary_outcome$name, "\n")
cat("factors     :", paste(vapply(spec$factors, function(f) f$name, ""), collapse = ", "), "\n")

book <- layout_from_spec(spec, seed = 42)
cat("\n--- the layout ---\n")
cat(nrow(book), "rows |", paste(names(book), collapse = ", "), "\n")
print(utils::head(book, 4))
nt <- attr(book, "layout_notes")
if (length(nt)) cat("notes:", paste(unlist(nt), collapse = " | "), "\n")

out <- file.path(tempdir(), "panel")
files <- write_design_package(book, spec, out)
cat("\nwrote:", paste(basename(files), collapse = ", "), "\n")

cat("\n--- simulators this spec asks for ---\n")
r <- simitall_routes(out)
print(r$routes[, intersect(c("route", "layer", "simulator", "status", "needs", "matched"), names(r$routes))])

paths <- simitall_from_biodes(out)
d <- utils::read.delim(paths[["metadata"]], check.names = FALSE)
cat("\n--- what Simitall simulated ---\n")
cat("files:", paste(names(paths), collapse = ", "), "\n")
print(utils::head(d[, intersect(c("sample_id", "rep", "block", "accession", "primary_outcome"), names(d))], 5))

tr <- jsonlite::read_json(paths[["truth"]], simplifyVector = TRUE)
cat("\n--- power basis ---\n")
pb <- tr$power_basis
if (is.null(pb)) cat("  (none: simitall older than 6e8c960)\n") else
  cat("  supportable:", isTRUE(pb$supportable), "|", pb$statement %||% "-", "\n")

cat("\n--- genome ---\n")
gn <- tr$genetics$genotype_source$genome
if (is.null(gn)) cat("  (no genome record)\n") else
  for (k in names(gn)) {
    v <- gn[[k]]
    if (length(v) == 1 && !is.list(v)) cat(sprintf("  %-22s %s\n", k, as.character(v)))
  }

cat("\n--- design fit ---\n")
df <- tr$design_fit
if (is.null(df)) cat("  no issue flagged  <- expected here: one factor, so no line x treatment interaction\n") else
  cat("  ", df$issue %||% "-", ":", df$note %||% "-", "\n")
