# Does a BioCore route actually simulate? Runs one route's design draft through the whole suite.
#
#   Rscript examples/test_route_to_simitall.R
#
# The draft below is Route B of the nutrient-uptake question, exactly as the advisor produced it. It is the
# good case: a real layout, a real replicate count, a real factor with real levels taken from one paper.
#
# The chain is studyforge_ask() -> make_design() -> write_design_package() -> simitall_from_biodes().
# studyforge_ask() returns the spec, not a layout; the layout is made separately from the spec's factor levels.
library(studyforge); library(simitall)

`%||%` <- function(a, b) if (is.null(a)) b else a   # base R only has this from 4.4

question <- "I want to study genes for nutrient uptake in roots of tef under low calcium"

# what draft_fix() in app/R/advisor.R builds from route$draft$fields and $factors
fix <- list(
  "design.chosen"        = "rcbd",
  "design.reps"          = 4L,
  "experimental_unit"    = "plant",
  "measurement_unit"     = "plant",
  "primary_outcome.name" = "Ca2+ deficiency significantly decreased root and shoot Ca, potassium (K), and",
  factors = list(list(name = "Ca2+", levels = list("1 mM Ca2+", "10 uM"), n_levels = 2))
)

# v4.31 adds these two: the simulators the route's own cards ask for, mapped by advisor/techniques.tsv
# (simitall_field, simitall_value) onto the words simitall/inst/suite/simulators.tsv matches on.
# Set WIRED=0 to see what the handoff did before v4.31.
if (!identical(Sys.getenv("WIRED"), "0")) {
  fix[["assays"]]            <- c("gwas", "rnaseq")
  fix[["population.mating"]] <- "ril"
  # v4.32: the germplasm as a factor. simitall recognises a genotype factor by name alone, so without one it
  # answered the genetics routes "needs_genotype_factor". No level names: Biodes makes them (layout_from_spec).
  fix$factors <- c(fix$factors, list(list(name = "line", n_levels = 60L)))
  # v4.33: simitall keys its genome table (inst/suite/organisms.tsv) on this. Without it a tef question is
  # mapped on a generic 5-chromosome, 100 kb genome and simitall says so in the genome record.
  fix[["organism"]] <- "tef"
}

a <- studyforge_ask(question, fix = fix)
spec <- a$spec
cat("\n--- what Biodes made of it ---\n")
cat("design      :", spec$design$chosen, "| reps:", spec$design$reps, "\n")
cat("unit        :", spec$experimental_unit, "| organism:", spec$organism %||% "(NOT SET)", "\n")
cat("outcome     :", spec$primary_outcome$name, "\n")
cat("outcome type:", spec$primary_outcome$type, "\n")
cat("factors     :", paste(vapply(spec$factors, function(f) f$name, ""), collapse = ", "), "\n")
cat("power       : mdd", spec$power$minimum_detectable_difference %||% NA,
    "| sd", spec$power$residual_sd %||% NA,
    "| power", spec$power$target_power %||% NA, "\n")
cat("assumed     :", paste(names(spec$assumptions %||% list()), collapse = ", "), "\n")

# The layout. layout_from_spec() is what Biodes itself uses: it reads EVERY factor off the spec, names the levels
# of one given only a count (line_1 .. line_60), and picks a factorial or split design when more than one factor is
# randomized. make_design() takes one factor's level names, so a layout built that way has no line column at all
# and simitall is right to answer "needs_genotype_factor" -- in that layout there is no genotype factor.
book <- layout_from_spec(spec, seed = 42)
cat("\n--- the layout ---\n")
cat(nrow(book), "rows |", paste(names(book), collapse = ", "), "\n")
print(utils::head(book, 6))

out <- file.path(tempdir(), "route_b")
files <- write_design_package(book, spec, out)
cat("\nwrote:", paste(basename(files), collapse = ", "), "\n")

# which simulators this spec switches on, without simulating anything
cat("\n--- simulators this spec asks for ---\n")
print(simitall_routes(out))

paths <- simitall_from_biodes(out)        # needs lme4; returns the files it wrote, not an object
cat("\n--- what Simitall simulated ---\n")
cat("files:", paste(names(paths), collapse = ", "), "\n\n")

d <- utils::read.delim(paths[["metadata"]], check.names = FALSE)
cat("columns:", paste(names(d), collapse = " | "), "\n")
print(utils::head(d[, intersect(c("sample_id", "rep", "block", "treatment", "primary_outcome"), names(d))], 8))

tr <- jsonlite::read_json(paths[["truth"]], simplifyVector = TRUE)
cat("\ntruth:", paste(names(tr), collapse = ", "), "\n")

# --- what simitall 6e8c960 added, and what each one is answering ---

# 1. is a power claim off this run supportable at all? With no residual SD and no stated effect it is not, and
#    the outcome is simulated on SD 1 / mean 0 rather than on an invented scale that looks like real units.
cat("\n--- power basis ---  (simitall", as.character(utils::packageVersion("simitall")), ")\n")
pb <- tr$power_basis
if (is.null(pb)) cat("  (none: simitall is older than 6e8c960)\n") else {
  cat("  supportable      :", isTRUE(pb$supportable), "| in units:", isTRUE(pb$supportable_in_units), "\n")
  cat("  effect source    :", pb$effect_source %||% "-", "\n")
  cat("  ", pb$statement %||% "-", "\n")
}

# 2. the genome the markers were drawn on. Generic unless spec$organism reached simitall.
cat("\n--- genome ---\n")
gn <- tr$genetics$genotype_source$genome
if (is.null(gn)) cat("  (no genome record: simitall is older than 6e8c960, or no genetics route ran)\n") else {
  # print whatever simitall put there rather than guessing field names: map_cM was a guess and it was wrong
  for (k in names(gn)) {
    v <- gn[[k]]
    if (length(v) == 1 && !is.list(v)) cat(sprintf("  %-22s %s\n", k, as.character(v)))
  }
}

# 3. is the design a sensible one for the genetics route it matched? 60 lines in a fixed interaction is not.
cat("\n--- design fit ---\n")
df <- tr$design_fit
if (is.null(df)) cat("  no issue flagged (or simitall is older than 6e8c960)\n") else cat("  ", df$issue %||% "-", ":", df$note %||% "-", "\n")

# The question this script exists to answer: is the simulated outcome a quantity that means anything?
# Simitall names the column "primary_outcome"; the label a reader sees is spec$primary_outcome$name,
# which is what Bioana and every report print as the trait.
cat("\nthe column is  : primary_outcome\n")
cat("its label is   :", spec$primary_outcome$name, "\n")
cat("If that label reads as a sentence or a finding rather than a measurable quantity,\n")
cat("the simulation is well-formed and the trait it claims to be is meaningless.\n")
