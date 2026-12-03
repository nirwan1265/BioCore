# Population studies (a breeding population, or a panel used to find a gene) are not comparisons of groups, so the
# comparison design must not be shown for them. The study kind is guessed from what Biodes and the intent model
# already produced (study_type, population fields, a mapping/association/prediction goal) and the user can change it.
# For a population study the user states the population structure in a panel; nothing is read from wording, and no
# simulation or power number is shown until the breeding simulation route is connected and validated.

population_goals <- c("association", "qtl_mapping", "genomic_prediction")

study_kind_guess <- function(spec) {
  goals <- unlist(spec$analysis$goals %||% spec$analysis$intent$analysis_goal)
  if (identical(spec$study_type, "breeding_genetics") || length(spec$population) || any(goals %in% population_goals)) "population" else "compare"
}

# mating schemes come from Simitall's own table; two choices it does not list are offered and marked as such
mating_choices <- function() {
  f <- system.file("suite", "mating_schemes.tsv", package = "simitall")
  tab <- if (nzchar(f)) utils::read.delim(f, stringsAsFactors = FALSE) else data.frame(mating = character(), note = character())
  tab <- tab[tab$mating != "default_mapping", , drop = FALSE]
  c("Not decided yet" = "", "No new crosses: an existing panel of lines or individuals" = "panel",
    "Random mating among the founders (not simulated yet)" = "random_mating",
    stats::setNames(tab$mating, paste0(tab$mating, ": ", tab$note)))
}

method_choices <- c("Mapping approach: not decided" = "", "GWAS on the individuals or lines" = "gwas",
                    "Bulk segregant analysis (pools of extremes)" = "bsa", "QTL mapping in a cross" = "qtl", "Genomic prediction" = "genomic_prediction")

# factors with no stated levels (none at all, or Biodes's own placeholders name_1, name_2, ...): the question never named those groups
unstated_level_factors <- function(spec) {
  nm <- vapply(spec$factors %||% list(), function(f) {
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

population_ui <- function(spec) {
  p <- spec$population %||% list()
  v <- function(x, d = "") if (is.null(x) || !length(x)) d else as.character(x[[1]])
  n <- function(x) { y <- suppressWarnings(as.numeric(v(x, NA))); if (is.na(y)) NA else y }
  div(class = "ask rep pop",
      h3("Your population"),
      div(class = "rep-note", "Fill in what you know; leave the rest. BioCore does not guess these from your wording."),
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
      actionButton("pop_save", "Save this population plan", class = "btn-primary mt-2"))
}

population_answers <- function(input) {
  num <- function(x) { y <- suppressWarnings(as.numeric(x)); if (length(y) && !is.na(y)) y else NULL }
  chr <- function(x) { y <- trimws(x %||% ""); if (nzchar(y)) y else NULL }
  Filter(Negate(is.null), list(
    parents = num(input$pop_founders), founder_description = chr(input$pop_founder_what), mating = chr(input$pop_mating),
    generations = num(input$pop_generations), offspring_grown = num(input$pop_grown), offspring_phenotyped = num(input$pop_phenotyped),
    trait = chr(input$pop_trait), mapping_method = chr(input$pop_method), genotyping = chr(input$pop_genotyping)))
}

population_summary_ui <- function(input) {
  a <- population_answers(input)
  have <- function(k) !is.null(a[[k]])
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
      if (length(missing)) p(class = "rep-warn", paste0("Still to decide: ", paste(missing, collapse = ", "), ".")),
      if (!is.null(warn)) p(class = "rep-warn", warn),
      p(class = "text-muted", paste("BioCore does not yet simulate breeding populations or compute power to find a gene, so no",
                                    "layout or power number is shown for this study. The plan is saved with the study files.")))
}

population_plan_md <- function(a, question) {
  c("# Population plan", "", paste0("Question: ", question), "",
    vapply(names(a), function(k) paste0("- ", gsub("_", " ", k), ": ", a[[k]]), ""), "",
    "Simulation and mapping power for population studies are not connected yet in BioCore.")
}
