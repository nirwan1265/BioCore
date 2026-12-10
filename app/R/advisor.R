# The literature advisor: what published studies did for the question, and plans built from them. The trial runs
# on a Hugging Face Space (BIOCORE_ADVISOR_URL; code in advisor_space/) with Google Gemini and the user's own key;
# the full advisor (Qwen2.5-72B, same papers) runs on the author's cluster and is offered by e-mail.

advisor_url <- function() Sys.getenv("BIOCORE_ADVISOR_URL", "https://nirwan1265-biocore-advisor.hf.space")

# Gradio API: POST the inputs, then GET the result stream ("event: complete" / "data: [markdown, summary]")
advisor_ask <- function(question, key, url = advisor_url(), timeout = 900, token = Sys.getenv("HF_TOKEN")) {
  post <- getFromNamespace(".sf_http_post_json", "studyforge")
  get <- getFromNamespace(".sf_http_get", "studyforge")
  hdr <- if (nzchar(token)) c(Authorization = paste("Bearer", token)) else character()
  for (base in c("/gradio_api/call/advise", "/call/advise")) {
    r <- tryCatch(post(paste0(url, base), list(data = list(question, key)), headers = hdr, timeout = 60),
                  error = function(e) list(status = 0L, text = conditionMessage(e)))
    if (identical(as.integer(r$status), 404L)) next
    if (!identical(as.integer(r$status), 200L))
      stop(sprintf("the advisor did not answer (HTTP %s): %s", r$status, substr(r$text %||% "", 1, 200)))
    id <- jsonlite::fromJSON(r$text)$event_id
    g <- tryCatch(get(paste0(url, base, "/", id), headers = hdr, timeout = timeout),
                  error = function(e) list(status = 0L, text = conditionMessage(e)))
    lines <- strsplit(g$text %||% "", "\n", fixed = TRUE)[[1]]
    k <- which(trimws(lines) == "event: complete")
    if (!length(k)) stop("the advisor stopped before answering: ", substr(g$text %||% "", 1, 300))
    d <- jsonlite::fromJSON(sub("^data:\\s*", "", lines[k[1] + 1]), simplifyVector = FALSE)
    # the Space starts with its own trial notice (a quote block); the BioCore panel shows its own above it
    md <- sub("^(>[^\n]*\n)+\n?", "", d[[1]])
    return(list(markdown = md, summary = d[[2]]))
  }
  stop("no advisor at ", url)
}

advisor_contact <- function() sprintf("mailto:%s?subject=BioCore%%20full%%20advisor",
                                      Sys.getenv("BIOCORE_REPORT_EMAIL", "tandukar.nirwan@gmail.com"))

# the panel: what it is, a key field when none is known, then one tab per route (its plan, draft and studies, with a
# button that designs it in Biodes), a tab to design from the question alone, and the full report
advisor_ui <- function(st) {
  if (is.null(st)) return(NULL)
  intro <- div(class = "advisor-intro small mb-2",
    strong("Literature advisor, trial (smaller model). "),
    "Routes come from study records of about 54,000 open-access papers, read by Google Gemini. ",
    "Be specific: name the organism, what you want to find or test, and the trait, treatment or gene. ",
    "Every study, quote and number is checked against the records; the full advisor (Qwen2.5-72B, same papers) ",
    "judges and plans better: ", tags$a(href = advisor_contact(), "contact the author"), " to use it.")
  if (isTRUE(st$need_key))
    return(div(class = "card p-3 mb-3", intro,
               div(class = "alert alert-warning", st$why %||% "The shared Gemini key has no requests left right now."),
               passwordInput("lit_key", "Your Gemini API key (free at aistudio.google.com; used for this request only)", width = "420px"),
               actionButton("ask_lit_key", "Ask with my key", class = "btn-primary btn-sm")))
  if (!is.null(st$error))
    return(div(class = "card p-3 mb-3", intro, div(class = "alert alert-warning mb-0",
               "The literature advisor did not answer (", st$error, "). The design below comes from your question alone.")))
  routes <- st$summary$routes %||% list()
  route_tab <- function(i) {
    ro <- routes[[i]]
    thin <- length(ro$evidence$thin %||% list()) > 0
    miss <- unlist(ro$misses %||% list())
    nav_panel(sprintf("Route %s: %s%s", LETTERS[i], gsub("_", " ", ro$approach), if (thin) " (thin)" else ""),
              value = paste0("route_", i),
      div(class = "route-pane",
          div(class = "route-go",
              actionButton(paste0("design_route_", i), "Design this experiment", class = "btn-primary route-design"),
              span(class = "small text-muted",
                   if (length(miss)) sprintf("No study on this route works on the %s part of your question.", paste(miss, collapse = ", "))
                   else if (thin) "The papers record almost no design for this route, so Biodes would start mostly from its own defaults."
                   else if (isTRUE(ro$templates_only)) "Biodes starts from these method templates' layout and units; edit anything."
                   else "Biodes starts from these studies' layout, replicates, units, response and factors; edit anything.")),
          shiny::markdown(ro$markdown %||% "")))
  }
  scratch <- nav_panel("Start from scratch", value = "scratch",
    div(class = "route-pane",
        p("Design from your question alone, without the published studies: Biodes fills what you did not say with ",
          "its defaults, and every one of them is listed and editable."),
        actionButton("design_scratch", "Design it from my question", class = "btn-primary route-design")))
  full <- nav_panel("Full report", value = "full", div(class = "route-pane", shiny::markdown(st$markdown)))
  tabs <- c(lapply(seq_along(routes), route_tab), list(scratch, full))
  div(class = "advisor-answer mb-3", intro,
      if (nzchar(st$summary$overview %||% "")) div(class = "advisor-overview", shiny::markdown(sub("^##\\s*Q\\d+\\.\\s*", "## ", st$summary$overview))),
      if (!length(routes)) div(class = "alert alert-warning", "No route could be built from the studies; see the full report, or start from scratch."),
      # whether the routes are stages of one study or alternatives to pick between: it decides whether designing
      # more than one of them now makes any sense, so it sits above the tabs rather than inside one
      if (nzchar(st$summary$programme_markdown %||% ""))
        div(class = if (length(st$summary$programme %||% list())) "route-programme stages" else "route-programme alts",
            shiny::markdown(st$summary$programme_markdown)),
      do.call(navset_card_tab, c(list(id = "route_tabs"), tabs)))
}

# the routes again on the simulate step, so the data is simulated for a route the papers describe rather than for
# whatever was designed last: which one is running now, and one button per alternative
sim_routes_ui <- function(st, current) {
  routes <- st$summary$routes %||% list()
  if (!length(routes)) return(NULL)
  one <- function(i) {
    ro <- routes[[i]]
    here <- identical(current, i)
    div(class = if (here) "sim-route here" else "sim-route",
        div(class = "sim-route-name", sprintf("Route %s: %s%s", LETTERS[i], gsub("_", " ", ro$approach),
                                              if (length(ro$evidence$thin %||% list())) " (thin)" else "")),
        div(class = "small text-muted mb-2", sprintf("from %s", ro$based_on %||% "the studies")),
        # the four lines say what separates this route from the others far faster than its plan does; the steps are
        # the fallback for a route whose studies record none of the four
        if (length(ro$shape)) tags$dl(class = "sim-route-shape",
                                      lapply(ro$shape, function(x) tagList(
                                        tags$dt(x$label %||% ""),
                                        tags$dd(paste(unlist(x$values %||% list()), collapse = "; ")))))
        else if (length(ro$steps)) tags$ol(class = "sim-route-steps",
                                      lapply(utils::head(ro$steps, 6),
                                             function(s) tags$li(if (is.character(s)) s else s$step %||% ""))),
        if (here) span(class = "badge-here", "simulating this one")
        else actionButton(paste0("sim_route_", i), "Simulate this route instead", class = "btn-outline-primary btn-sm"))
  }
  div(class = "card p-3 mb-3",
      div(class = "mb-2", strong("Which published route is this?"),
          span(class = "small text-muted", " Simitall fills the chosen route's design with data; switching redesigns and simulates again.")),
      div(class = "sim-routes", lapply(seq_along(routes), one),
          div(class = if (is.null(current)) "sim-route here" else "sim-route",
              div(class = "sim-route-name", "From your question alone"),
              div(class = "small text-muted mb-2", "no published studies"),
              if (is.null(current)) span(class = "badge-here", "simulating this one")
              else actionButton("sim_route_scratch", "Simulate this instead", class = "btn-outline-primary btn-sm"))))
}

# the fix Biodes starts from for one route: values from the papers, marked as such (attr "papers": path -> studies)
draft_fix <- function(dr) {
  f <- dr$fields %||% list()
  fix <- list()
  for (k in names(f)) fix[[k]] <- if (k == "design.reps") as.integer(f[[k]]) else f[[k]]
  # only what the studies varied as a treatment goes to Biodes as a factor. The times a study sampled at are not a
  # treatment, and sending them as one replaced the comparison Biodes had read from the question (a knockout against
  # a control became D8.5 against D14.5), so they are carried separately and shown as sampling times instead.
  treat <- Filter(function(x) !identical(x$role, "time"), dr$factors %||% list())
  times <- Filter(function(x) identical(x$role, "time"), dr$factors %||% list())
  # germplasm comes as a count with no level names (200 lines): Biodes names them itself in layout_from_spec, so
  # the count is carried through rather than flattened to levels = list() and n_levels = 0
  if (length(treat)) fix$factors <- lapply(treat, function(x) {
    lv <- as.list(unlist(x$levels))
    if (length(lv)) list(name = x$name, levels = lv, n_levels = length(lv))
    else list(name = x$name, n_levels = as.integer(x$n_levels %||% 0))
  })
  papers <- dr$sources %||% list()
  if (length(treat)) papers$factors <- paste(vapply(treat, function(x) x$source %||% x$from %||% "", ""), collapse = "; ")
  attr(fix, "papers") <- papers
  attr(fix, "timepoints") <- times
  attr(fix, "other_organism") <- dr$other_organism
  fix
}
