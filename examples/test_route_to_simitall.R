# Does a BioCore route actually simulate? Runs one route's design draft through the whole suite.
#
#   Rscript examples/test_route_to_simitall.R
#
# The draft below is Route B of the nutrient-uptake question, exactly as the advisor produced it. It is the
# good case: a real layout, a real replicate count, a real factor with real levels taken from one paper.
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

out <- file.path(tempdir(), "route_b")
write_design_package(a$book, spec, out)
cat("\nwrote:", paste(list.files(out), collapse = ", "), "\n")

sim <- simitall_from_biodes(out)
cat("\n--- what Simitall simulated ---\n")
str(sim$data, max.level = 1)
cat("truth:", paste(names(sim$truth), collapse = ", "), "\n")

# The question this script exists to answer: is the simulated outcome a quantity that means anything?
cat("\nsimulated outcome column:", spec$primary_outcome$name, "\n")
cat("If that reads as a sentence or a finding rather than a measurable quantity,\n")
cat("the simulation is well-formed and meaningless, which is the failure to look for.\n")
