# "What counts as a replicate here?" — three questions about the study's replicate structure, pre-filled with
# Biodes's reading and answered (or confirmed) by the user. The explanation underneath is computed by
# studyforge::explain_replication() from the answers alone, so it updates as the user changes them and is the same
# statistics every time: what each treatment is applied to is the replicate; things measured or pooled inside it,
# and repeated measurements of it, never add replicates; pooling several of them together divides n.

replicate_prefill <- function(spec, fix) {
  eu <- spec$experimental_unit; eu <- if (is.list(eu)) str1(eu$name %||% eu$unit %||% eu) else str1(eu)
  sub <- suppressWarnings(as.integer(num1(spec$subsamples_per_unit)))
  rf <- unlist(spec$repeated_factors)
  list(unit = eu, n = num1(spec$design$reps),
       sampling = if (!is.na(sub) && sub > 1) "subsamples" else "whole",
       k = if (!is.na(sub) && sub > 1) sub else 2L,
       inner = { m <- str1(spec$measurement_unit); if (nzchar(m) && !identical(m, eu)) m else "" },
       repeated = if (length(rf)) "yes" else "no", factor = if (length(rf)) rf[1] else "",
       confirmed = "experimental_unit" %in% names(fix),
       n_source = if (!"design.reps" %in% names(fix)) str1(spec$assumptions[["design.reps"]]) else "")
}

replicate_ui <- function(spec, fix) {
  p <- replicate_prefill(spec, fix)
  fnames <- vapply(spec$factors %||% list(), function(f) f$name %||% "", ""); fnames <- fnames[nzchar(fnames)]
  u <- if (nzchar(p$unit)) p$unit else "one"
  div(class = "ask rep",
      h3("What counts as a replicate here?"),
      div(class = "rep-note", if (p$confirmed) "Your answers, used in the design below. Change any of them and redesign."
          else "Biodes filled these in from your question. Check them: they decide your n, and everything below depends on it."),
      div(class = "rep-q", span(class = "rep-num", "1"), "What does each treatment get applied to on its own?"),
      div(class = "rep-row",
          textInput("rep_unit", NULL, p$unit, width = "260px", placeholder = "a pot, a cage, a mouse, a chamber"),
          div(class = "rep-inline", "How many per group?"),
          numericInput("rep_n", NULL, if (is.na(p$n)) 3 else p$n, min = 1, max = 500, step = 1, width = "110px")),
      # where the count came from when Biodes assumed it (a-priori power with a textbook effect size, published
      # practice, or a layout default), so a number like 64 is never shown without its reason
      if (nzchar(p$n_source)) div(class = "rep-note", paste0(sub("^assumed default: ", "Assumed: ", p$n_source),
                                                          ". Change it, or give your expected difference in the plan.")),
      div(class = "rep-q", span(class = "rep-num", "2"), sprintf("What do you measure from each %s?", u)),
      radioButtons("rep_sampling", NULL, selected = p$sampling, choices = c(
        "The whole thing, once" = "whole",
        "Several things inside it, each measured on its own (leaves, plants, cells)" = "subsamples",
        "Several things inside it, pooled into one sample" = "pool_within",
        "Several of them pooled together into one sample" = "pool_across")),
      conditionalPanel("input.rep_sampling != 'whole'", div(class = "rep-row",
          div(class = "rep-inline", "How many?"), numericInput("rep_k", NULL, p$k, min = 2, max = 1000, step = 1, width = "110px"),
          conditionalPanel("input.rep_sampling != 'pool_across'", div(class = "rep-row",
              div(class = "rep-inline", "What are they?"),
              textInput("rep_inner", NULL, p$inner, width = "220px", placeholder = "plants, leaves, cells"))))),
      div(class = "rep-q", span(class = "rep-num", "3"), sprintf("Is the same %s measured more than once (over time, before and after)?", u)),
      radioButtons("rep_repeated", NULL, selected = p$repeated, inline = TRUE, choices = c("No" = "no", "Yes" = "yes")),
      conditionalPanel("input.rep_repeated == 'yes'", div(class = "rep-row",
          div(class = "rep-inline", "How many times?"), numericInput("rep_times", NULL, 2, min = 2, max = 100, step = 1, width = "110px"),
          div(class = "rep-inline", "Along which factor?"),
          selectInput("rep_factor", NULL, choices = c("(not one of the factors)" = "", fnames), selected = p$factor,
                      width = "220px", selectize = FALSE))),
      uiOutput("rep_explain"),
      actionButton("rep_apply", "Use these answers and redesign", class = "btn-primary mt-2"))
}

# the user's current answers, as explain_replication() arguments
replicate_answers <- function(input) {
  s <- input$rep_sampling %||% "whole"
  list(unit = trimws(input$rep_unit %||% ""), n_per_group = input$rep_n, sampling = s,
       k = if (s == "whole") 1 else input$rep_k, inner = if (s %in% c("subsamples", "pool_within")) input$rep_inner else NULL,
       repeated = identical(input$rep_repeated, "yes"), times = input$rep_times, repeated_factor = input$rep_factor)
}

replicate_explanation_ui <- function(input) {
  ans <- replicate_answers(input)
  if (!nzchar(ans$unit)) return(div(class = "rep-explain", "Say what each treatment is applied to, and the explanation appears here."))
  r <- tryCatch(do.call(explain_replication, ans), error = function(e) e)
  if (inherits(r, "error")) return(div(class = "rep-explain", conditionMessage(r)))
  div(class = "rep-explain",
      div(class = "rep-n", sprintf("n = %d independent per group", r$n_independent), span(class = "rep-unit", paste0("(", r$analysis_unit, ")"))),
      lapply(r$lines, function(l) p(l)),
      lapply(r$warnings, function(w) p(class = "rep-warn", w)))
}
