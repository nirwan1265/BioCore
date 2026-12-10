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
}

a <- studyforge_ask(question, fix = fix)
spec <- a$spec
cat("\n--- what Biodes made of it ---\n")
cat("design      :", spec$design$chosen, "| reps:", spec$design$reps, "\n")
cat("unit        :", spec$experimental_unit, "\n")
cat("outcome     :", spec$primary_outcome$name, "\n")
cat("outcome type:", spec$primary_outcome$type, "\n")
cat("factors     :", paste(vapply(spec$factors, function(f) f$name, ""), collapse = ", "), "\n")
cat("power       : mdd", spec$power$minimum_detectable_difference %||% NA,
    "| sd", spec$power$residual_sd %||% NA,
    "| power", spec$power$target_power %||% NA, "\n")
cat("assumed     :", paste(names(spec$assumptions %||% list()), collapse = ", "), "\n")

# the layout. make_design() takes the treatment names, not the spec, so they come off the spec's first factor.
ftr <- Filter(function(f) length(unlist(f$levels)), spec$factors)   # make_design needs named levels
trt <- unlist(ftr[[1]]$levels)
book <- make_design(spec$design$chosen %||% "rcbd", trt,
                    reps = as.integer(spec$design$reps %||% 4), seed = 42)
cat("\n--- the layout ---\n"); print(utils::head(book, 6))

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

# The question this script exists to answer: is the simulated outcome a quantity that means anything?
# Simitall names the column "primary_outcome"; the label a reader sees is spec$primary_outcome$name,
# which is what Bioana and every report print as the trait.
cat("\nthe column is  : primary_outcome\n")
cat("its label is   :", spec$primary_outcome$name, "\n")
cat("If that label reads as a sentence or a finding rather than a measurable quantity,\n")
cat("the simulation is well-formed and the trait it claims to be is meaningless.\n")
