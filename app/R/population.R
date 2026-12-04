# Population studies (a breeding population, or a panel used to find a gene) are not comparisons of groups, so the
# comparison design must not be shown for them. The study kind is guessed from what Biodes and the intent model
# already produced (study_type, population fields, a mapping/association/prediction goal) and the user can change it.
# For a population study the user states the population structure in a panel. With "Fill gaps with defaults" on,
# empty fields get Simitall's own defaults, each marked as a default with where it comes from. "Simulate this
# population" builds a one-row-per-individual design and runs Simitall's breeding simulator on it (crosses, panels and
# random mating). No power to find a gene is shown: that needs a mapping scan, which is not connected yet.

population_goals <- c("association", "qtl_mapping", "genomic_prediction")

study_kind_guess <- function(spec) {
  goals <- unlist(spec$analysis$goals %||% spec$analysis$intent$analysis_goal)
  if (identical(spec$study_type, "breeding_genetics") || length(spec$population) || any(goals %in% population_goals)) "population" else "compare"
}

# mating schemes come from Simitall's own table (random mating included); "panel" (no new crosses) is offered as well
mating_table <- function() {
  f <- system.file("suite", "mating_schemes.tsv", package = "simitall")
  if (nzchar(f)) utils::read.delim(f, stringsAsFactors = FALSE)
  else data.frame(mating = character(), scheme = character(), n_founders = integer(), self_generations = integer(), note = character())
}
mating_choices <- function() {
  tab <- mating_table()
  tab <- tab[tab$mating != "default_mapping", , drop = FALSE]
  c("Not decided yet" = "", "No new crosses: an existing panel of lines or individuals" = "panel",
    stats::setNames(tab$mating, paste0(tab$mating, ": ", tab$note)))
}

goal_methods <- c(qtl_mapping = "qtl", association = "gwas", genomic_prediction = "genomic_prediction")
n_offspring_default <- 100L   # simulate_breeding() --n_offspring default

# Defaults for the empty fields of a population study, each with its source. Only Simitall's own rules and tables:
# the mating rule follows simitall (mating_schemes.tsv default_mapping for QTL mapping; a breeding study with no
# mating is a diversity panel, simulators.tsv genetics_study_type); founders and generations come from the chosen
# mating's row of mating_schemes.tsv.
population_defaults <- function(spec, mating = NULL) {
  goals <- unlist(spec$analysis$goals %||% spec$analysis$intent$analysis_goal)
  tab <- mating_table()
  src <- list()
  if (is.null(mating) || !nzchar(mating)) {
    if (any(goals == "qtl_mapping") && any(tab$mating == "default_mapping")) {
      dm <- tab[tab$mating == "default_mapping", ][1, ]
      mating <- tab$mating[tab$scheme == dm$scheme & tab$mating != "default_mapping"][1]
      src$mating <- sprintf("Simitall's default for QTL mapping when no mating is given (%s)", dm$scheme)
    } else {
      mating <- "panel"
      src$mating <- "Simitall: a breeding study that names no mating is simulated as a panel"
    }
  }
  row <- tab[tab$mating == mating, , drop = FALSE]
  founders <- if (nrow(row)) as.integer(row$n_founders[1]) else n_offspring_default
  gens <- if (nrow(row)) as.integer(row$self_generations[1]) else 0L
  src$parents <- if (nrow(row)) sprintf("mating_schemes.tsv, %s", mating) else "the panel is the individuals you phenotype"
  src$generations <- if (nrow(row)) sprintf("mating_schemes.tsv, %s", mating) else "a panel has no mating generations"
  src$offspring_grown <- src$offspring_phenotyped <- "Simitall's simulate_breeding() default population size"
  method <- unname(goal_methods[intersect(goals, names(goal_methods))][1])
  src$mapping_method <- if (!is.na(method %||% NA)) "from the goal the intent model read" else NULL
  src$genotyping <- "Simitall simulates SNP genotypes"
  list(value = list(mating = mating, parents = founders, generations = gens, offspring_grown = n_offspring_default,
                    offspring_phenotyped = n_offspring_default, mapping_method = if (is.na(method %||% NA)) NULL else method,
                    genotyping = "SNP markers"),
       source = src)
}

method_choices <- c("Mapping approach: not decided" = "", "GWAS on the individuals or lines" = "gwas",
                    "Bulk segregant analysis (pools of extremes)" = "bsa", "QTL mapping in a cross" = "qtl", "Genomic prediction" = "genomic_prediction")

# factors with no stated levels (none at all, or Biodes's own placeholders name_1, name_2, ...): the question never named those groups
unstated_level_factors <- function(spec) {
  # only factors the intent model read as groups (not applied): a treatment with unnamed levels is not a trait
  terms <- spec$analysis$intent$goal_terms %||% list()
  roles <- stats::setNames(vapply(terms, function(t) t$role %||% "", ""),
                           vapply(terms, function(t) t$spec_factor %||% t$factor %||% "", ""))
  nm <- vapply(spec$factors %||% list(), function(f) {
    if (!identical(unname(roles[f$name %||% ""]), "group")) return("")
    lv <- unlist(f$levels); n <- f$name %||% ""
    if (nzchar(n) && (!length(lv) || all(lv == paste0(n, "_", seq_along(lv))))) n else ""
  }, "")
  nm[nzchar(nm)]
}

study_kind_ui <- function(kind, spec = NULL) {
  un <- if (identical(kind, "compare") && !is.null(spec)) unstated_level_factors(spec) else character()
  div(class = "kind-row",
      span(class = "kind-label", "This is"),
      radioButtons("study_kind", NULL, inline = TRUE, selected = kind, choices = c(
        "a comparison of groups (treatments, genotypes, conditions)" = "compare",
        "a population study: a breeding population, or finding a gene" = "population")),
      if (length(un)) div(class = "kind-hint", sprintf(paste(
        "Your question never names the groups of %s, so Biodes made up placeholders. If %s is a trait you measure",
        "in a population (for example to find a gene), choose population study."), paste(un, collapse = ", "), un[1])))
}

population_ui <- function(spec, use_defaults = TRUE) {
  p <- spec$population %||% list()
  v <- function(x, d = "") if (is.null(x) || !length(x)) d else as.character(x[[1]])
  n <- function(x) { y <- suppressWarnings(as.numeric(v(x, NA))); if (is.na(y)) NA else y }
  if (!is.na(n(p$parents)) && n(p$parents) < 2) p$parents <- NULL   # a population needs at least two founders
  if (use_defaults) {
    d <- population_defaults(spec, v(p$mating))$value
    for (k in names(d)) if (is.null(p[[k]]) || !length(p[[k]]) || !nzchar(v(p[[k]]))) p[[k]] <- d[[k]]
  }
  div(class = "ask rep pop",
      h3("Your population"),
      div(class = "rep-note", if (use_defaults) "What you stated, with Simitall's defaults for the rest (marked default below). Change anything."
                              else "Fill in what you know; leave the rest. BioCore does not guess these from your wording."),
      div(class = "rep-q", span(class = "rep-num", "1"), "What do you start from?"),
      div(class = "rep-row",
          numericInput("pop_founders", NULL, n(p$parents %||% p$founders), min = 1, step = 1, width = "120px"),
          textInput("pop_founder_what", NULL, v(p$founder_description), width = "320px", placeholder = "e.g. seedlings, inbred lines, accessions")),
      div(class = "rep-q", span(class = "rep-num", "2"), "How are they mated?"),
      selectInput("pop_mating", NULL, choices = mating_choices(), selected = v(p$mating), width = "520px", selectize = FALSE),
      div(class = "rep-row",
          div(class = "rep-inline", "Generations of mating"), numericInput("pop_generations", NULL, n(p$generations), min = 0, step = 1, width = "110px")),
      div(class = "rep-q", span(class = "rep-num", "3"), "How many offspring (or individuals) do you grow and phenotype?"),
      div(class = "rep-row",
          div(class = "rep-inline", "Grown"), numericInput("pop_grown", NULL, n(p$offspring_grown), min = 1, step = 1, width = "120px"),
          div(class = "rep-inline", "Phenotyped"), numericInput("pop_phenotyped", NULL, n(p$offspring_phenotyped), min = 1, step = 1, width = "120px")),
      div(class = "rep-q", span(class = "rep-num", "4"), "What trait, and how will you find the gene?"),
      div(class = "rep-row",
          textInput("pop_trait", NULL, v(p$trait %||% spec$primary_outcome$name), width = "260px", placeholder = "e.g. plant height"),
          selectInput("pop_method", NULL, selected = v(p$mapping_method), width = "300px", selectize = FALSE, choices = method_choices)),
      div(class = "rep-row",
          div(class = "rep-inline", "Genotyping"), textInput("pop_genotyping", NULL, v(p$genotyping), width = "360px", placeholder = "e.g. GBS, SNP array, whole-genome resequencing")),
      uiOutput("pop_summary"),
      div(class = "d-flex gap-2 mt-2",
          actionButton("pop_simulate", "Simulate this population", class = "btn-primary"),
          actionButton("pop_save", "Save this population plan", class = "btn-outline-secondary")))
}

population_answers <- function(input) {
  num <- function(x) { y <- suppressWarnings(as.numeric(x)); if (length(y) && !is.na(y)) y else NULL }
  chr <- function(x) { y <- trimws(x %||% ""); if (nzchar(y)) y else NULL }
  Filter(Negate(is.null), list(
    parents = num(input$pop_founders), founder_description = chr(input$pop_founder_what), mating = chr(input$pop_mating),
    generations = num(input$pop_generations), offspring_grown = num(input$pop_grown), offspring_phenotyped = num(input$pop_phenotyped),
    trait = chr(input$pop_trait), mapping_method = chr(input$pop_method), genotyping = chr(input$pop_genotyping)))
}

population_summary_ui <- function(input, spec = NULL, use_defaults = TRUE) {
  a <- population_answers(input)
  have <- function(k) !is.null(a[[k]])
  # which answers are still Simitall's defaults (the reading did not state them and the user did not change them)
  dflt <- if (use_defaults && !is.null(spec)) {
    stated <- spec$population %||% list()
    if (!is.null(stated$parents) && suppressWarnings(as.numeric(stated$parents[[1]])) < 2) stated$parents <- NULL
    d <- population_defaults(spec, a$mating)
    d$value$mating <- population_defaults(spec, NULL)$value$mating
    d$source$mating <- population_defaults(spec, NULL)$source$mating
    same <- function(k) is.null(stated[[k]]) && !is.null(d$source[[k]]) && identical(as.character(a[[k]]), as.character(d$value[[k]]))
    d$source[Filter(same, names(d$value))]
  } else list()
  ch <- mating_choices(); mating_label <- names(ch)[match(a$mating %||% "", ch)]
  lines <- c(
    if (have("parents")) sprintf("Start: %s %s.", format(a$parents, big.mark = ","), a$founder_description %||% "founders"),
    if (have("mating")) sprintf("Mating: %s%s.", mating_label %||% a$mating, if (have("generations")) sprintf(", %s generation(s)", a$generations) else ""),
    if (have("offspring_grown") || have("offspring_phenotyped"))
      sprintf("Grow %s, phenotype %s.", if (have("offspring_grown")) format(a$offspring_grown, big.mark = ",") else "?",
              if (have("offspring_phenotyped")) format(a$offspring_phenotyped, big.mark = ",") else "?"),
    if (have("trait")) sprintf("Trait: %s.", a$trait),
    if (have("mapping_method")) sprintf("Approach: %s%s.", names(method_choices)[match(a$mapping_method, method_choices)] %||% a$mapping_method, if (have("genotyping")) paste0(", genotyped by ", a$genotyping) else ""))
  missing <- c(if (!have("parents")) "how many founders", if (!have("mating")) "how they are mated",
               if (!have("offspring_phenotyped")) "how many are phenotyped", if (!have("trait")) "the trait",
               if (!have("mapping_method")) "how the gene will be found", if (!have("genotyping")) "how they are genotyped")
  warn <- if (have("offspring_phenotyped") && have("offspring_grown") && a$offspring_phenotyped > a$offspring_grown)
    "More phenotyped than grown: check the two numbers."
  div(class = "rep-explain",
      if (length(lines)) lapply(lines, p) else p("Nothing filled in yet."),
      if (length(dflt)) p(class = "text-muted", "Defaults: ", paste(sprintf("%s (%s)", gsub("_", " ", sub("^parents$", "founders", names(dflt))), unlist(dflt)), collapse = "; "), "."),
      if (length(missing)) p(class = "rep-warn", paste0("Still to decide: ", paste(missing, collapse = ", "), ".")),
      if (!is.null(warn)) p(class = "rep-warn", warn),
      p(class = "text-muted", paste("Simulate this population makes the individuals, their genotypes and a trait with planted genes.",
                                    "Power to find the gene is not computed yet: that needs a mapping scan, which is not connected.")))
}

population_plan_md <- function(a, question) {
  c("# Population plan", "", paste0("Question: ", question), "",
    vapply(names(a), function(k) paste0("- ", gsub("_", " ", k), ": ", a[[k]]), ""), "",
    "Mapping power for population studies is not computed yet in BioCore.")
}


# ---- simulation of a population study ----
# One row per individual (or line), unreplicated: a CRD with reps = 1 and the individuals as the levels of a genotype
# factor, so Simitall's genetics layer gives each its genotypes. population.mating picks the breeding scheme (a cross,
# random mating) and is left out for a panel. The genome is scaled down (chromosome_length_bp) so the app answers in
# well under a minute; the value is listed with the results.
population_sim_genome_bp <- 5000L

population_simulate <- function(a, spec, seed, dir) {
  n <- as.integer(a$offspring_phenotyped %||% a$offspring_grown %||% n_offspring_default)
  if (is.na(n) || n < 10) stop("Give at least 10 individuals to phenotype.", call. = FALSE)
  goals <- unlist(spec$analysis$goals %||% spec$analysis$intent$analysis_goal)
  goal <- intersect(goals, population_goals)[1]
  pop <- Filter(Negate(is.null), list(mating = if (!identical(a$mating, "panel")) a$mating, parents = a$parents, generations = a$generations))
  sim_spec <- list(system = spec$system %||% "field", organism = spec$organism, study_type = "breeding_genetics",
                   factors = list(list(name = "genotype", n_levels = n)),
                   design = list(reps = 1, chosen = "crd", randomization_seed = seed),
                   primary_outcome = list(name = a$trait %||% spec$primary_outcome$name %||% "trait", type = "continuous"),
                   power = list(residual_sd = 1, minimum_detectable_difference = 1),
                   analysis = if (!is.na(goal %||% NA)) list(goals = list(goal)),
                   population = pop)
  sim_spec <- Filter(Negate(is.null), sim_spec)
  unlink(dir, recursive = TRUE)
  book <- studyforge::layout_from_spec(sim_spec, seed = seed)
  suppressMessages(studyforge::write_design_package(book, sim_spec, dir))
  msgs <- character()
  withCallingHandlers(utils::capture.output(simitall_from_biodes(dir, seed = seed,
                        params = list(suite_genotype_cross = list(chromosome_length_bp = population_sim_genome_bp)))),
                      message = function(m) { msgs <<- c(msgs, trimws(conditionMessage(m))); invokeRestart("muffleMessage") })
  tr <- jsonlite::read_json(file.path(dir, "sim_truth.json"))
  src <- tr$genetics$genotype_source %||% list()
  anc <- file.path(dir, "genetic_truth", "founder_ancestry.tsv")
  check <- NULL; figs <- character()
  if (file.exists(anc) && !is.null(src$scheme)) {
    sch <- src$scheme
    check <- tryCatch(suppressWarnings(summarize_breeding_population(
      anc, sch, parent1 = "hap1", backcrosses = as.integer(src$backcross_generations %||% 0),
      self_generations = as.integer(src$self_generations %||% 0), n_founders = as.integer(src$n_founders %||% 2))), error = function(e) NULL)
    if (!is.null(check)) figs <- tryCatch(plot_breeding_population(anc, check, file.path(dir, "figures"), n_lines = 20L), error = function(e) character())
  }
  n_chrom <- if (file.exists(anc)) length(unique(utils::read.delim(anc, stringsAsFactors = FALSE)$chromosome)) else NULL
  list(dir = dir, n = n, truth = tr, source = src, check = check, figures = figs, messages = msgs, n_chrom = n_chrom,
       genome_bp = population_sim_genome_bp, inputs = list(mating = a$mating %||% "panel", parents = a$parents, generations = a$generations))
}

population_sim_lines <- function(r) {
  g <- r$truth$genetics %||% list(); s <- r$source
  m <- if (!is.null(r$check)) r$check$metrics else NULL
  how <- switch(s$source %||% "",
    cross = if (identical(s$scheme, "RANDOM")) sprintf("%s founders (two haplotypes each), random mating for %s generation(s)", s$n_founders, s$self_generations)
            else sprintf("%s cross from %s founders", s$scheme, s$n_founders),
    diversity_panel = sprintf("a panel of unrelated %s", if (isTRUE(s$inbred)) "inbred lines" else "outbred individuals"),
    "?")
  c(sprintf("%d individuals: %s.", r$n, how),
    sprintf("%s markers%s (genome scaled down so the app answers quickly).", format(g$n_markers %||% NA, big.mark = ","),
            if (!is.null(r$n_chrom)) sprintf(" on %d chromosomes of %s bp each", r$n_chrom, format(r$genome_bp, big.mark = ",")) else ""),
    sprintf("Trait: %d planted genes (QTN), %s model, heritability %s.", as.integer(g$n_add_qtn %||% 0) + as.integer(g$n_dom_qtn %||% 0),
            g$phenotype_model %||% "?", g$heritability %||% "?"),
    if (!is.null(m) && !is.na(m$expected_heterozygosity))
      sprintf("Heterozygosity (share of the genome from two different founder haplotypes): %.3f; theory %.3f%s.", m$heterozygosity,
              m$expected_heterozygosity, if (identical(s$scheme, "RANDOM")) " (one population drifts around the theory; it holds on average over repeats)" else ""),
    "Not computed yet: the power to find these genes. That needs a mapping scan on this population.")
}

population_sim_ui <- function(r) {
  q <- file.path(r$dir, "genetic_truth", "qtn_truth.tsv")
  tagList(
    div(class = "design-sentence", "Simulated population"),
    div(class = "rep-explain", lapply(population_sim_lines(r), p)),
    layout_columns(col_widths = c(6, 6), fill = FALSE,
      card(fill = FALSE, card_header("Planted genes (the truth a mapping scan should find)"), tableOutput("pop_qtn")),
      card(fill = FALSE, card_header("The trait in the simulated individuals"), plotOutput("pop_trait", height = "300px"))),
    if (length(r$figures)) card(fill = FALSE, card_header("Which founder each chromosome segment came from"),
                                imageOutput("pop_paint", height = "auto")),
    div(class = "text-muted mt-2", "Every file (genotypes.vcf, genetic_truth/, sim_truth.json) is in the study folder download."))
}

population_qtn_table <- function(r) {
  f <- file.path(r$dir, "genetic_truth", "qtn_truth.tsv")
  if (!file.exists(f)) return(NULL)
  q <- utils::read.delim(f, stringsAsFactors = FALSE)
  q <- q[order(-abs(q$effect)), , drop = FALSE]
  data.frame(gene = q$marker_id, chromosome = q$seqname, position = q$pos, effect = round(q$effect, 3), allele_frequency = round(q$maf, 3))
}

population_trait_plot <- function(r) {
  m <- utils::read.delim(file.path(r$dir, "sample_metadata_template.tsv"), stringsAsFactors = FALSE)
  d <- data.frame(y = suppressWarnings(as.numeric(m$primary_outcome)))
  ggplot2::ggplot(d, ggplot2::aes(y)) + ggplot2::geom_histogram(bins = 20, fill = "#7A9CC6", colour = NA) +
    ggplot2::labs(x = r$truth$outcome %||% "trait", y = "individuals") + ggplot2::theme_minimal()
}
