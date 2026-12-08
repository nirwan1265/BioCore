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

# the panel: what it is, a key field when none is known, then the answer
advisor_ui <- function(st) {
  if (is.null(st)) return(NULL)
  intro <- div(class = "alert alert-secondary small mb-2",
    strong("Literature advisor, trial (smaller model). "),
    "Answers come from study records of about 54,000 open-access papers, written by Google Gemini with your key. ",
    "Be specific and clear: name the organism, what you want to find, test or develop, and the trait, treatment or gene. ",
    "Every study, quote and number shown is checked against the records; the full advisor (Qwen2.5-72B, same papers) ",
    "judges and plans better: ", tags$a(href = advisor_contact(), "contact the author"), " to use it.")
  if (isTRUE(st$need_key))
    return(div(class = "card p-3 mb-3", intro,
               div(class = "alert alert-warning", st$why %||% "The shared Gemini key has no free requests left right now."),
               passwordInput("lit_key", "Your Gemini API key (free at aistudio.google.com; used for this request only)", width = "420px"),
               actionButton("ask_lit_key", "Ask with my key", class = "btn-primary btn-sm")))
  if (!is.null(st$error))
    return(div(class = "card p-3 mb-3", intro, div(class = "alert alert-warning mb-0", st$error)))
  div(class = "card p-3 mb-3 advisor-answer", intro, shiny::markdown(st$markdown))
}
