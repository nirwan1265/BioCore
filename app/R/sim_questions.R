# The questions Simitall has no answer for.
#
# Simitall d5d096c marks 41 parameters as moving a power answer, and every one left unanswered is a default the
# power number silently rests on: heritability 0.5, a screen's depth and effect, an assay's read count. It
# returns them from simitall_questions(dir) with an ask, a default, a unit, a range, a source and an
# answer_field, and takes them back through simitall_answer(dir, answers), which types plain text from a Shiny
# input and rejects what it cannot read.
#
# Nothing asked them, which is why this file exists. The literature supplies structure -- design, organism,
# assays, goals -- and the researcher supplies quantities: measured three times over 53,981 cards, where a
# residual SD appears in 0.5% and heritability in 0.3%. So these cannot be filled in from the corpus, and a
# default nobody chose is the one thing a power claim must not be built on.
#
# Everything here is defensive: an older simitall has no simitall_questions(), and a design directory may have
# no open questions at all. Both cases return NULL and the app shows nothing.

sim_q_id <- function(field) paste0("q_", gsub("[^A-Za-z0-9]+", "_", field))

#' The open power questions for a design directory, or NULL
sim_questions <- function(d) {
  if (is.null(d) || !nzchar(d) || !is.function(getFromNamespace0("simitall_questions"))) return(NULL)
  q <- tryCatch(simitall::simitall_questions(d, power_only = TRUE), error = function(e) NULL)
  if (!is.data.frame(q) || !nrow(q) || !"answer_field" %in% names(q)) return(NULL)
  q
}

# simitall_questions() arrived in d5d096c; older installs do not have it
getFromNamespace0 <- function(nm) {
  if (!requireNamespace("simitall", quietly = TRUE)) return(NULL)
  tryCatch(get(nm, envir = asNamespace("simitall")), error = function(e) NULL)
}

#' One row per open question, in the same shape as the rest of the editor
sim_questions_ui <- function(d) {
  q <- sim_questions(d)
  if (is.null(q)) return(NULL)
  rows <- lapply(seq_len(nrow(q)), function(i) {
    r <- q[i, ]
    rng <- paste(c(if (nzchar(r$unit %|na|% "")) r$unit, r$range %|na|% "", r$source %|na|% ""), collapse = " - ")
    param_row(r$ask %|na|% r$argument,
              sprintf("%s. Left blank it stays at %s, and the run reports that it did.",
                      r$simulator, r$default %|na|% "its default"),
              textInput(sim_q_id(r$answer_field), NULL, value = "",
                        placeholder = as.character(r$default %|na|% ""), width = "100%"),
              "unset", rng)
  })
  div(class = "sim-questions",
      h4(class = "group-h", sprintf("%d question%s Simitall has no answer for",
                                    nrow(q), if (nrow(q) == 1) "" else "s")),
      div(class = "text-muted small mb-2",
          "Each of these moves the power answer. Anything left blank keeps Simitall's default and is listed ",
          "under open_questions, and the power basis says the number rests on it. ",
          "These are not in the literature: across 53,981 papers a residual SD appears in 0.5% and ",
          "heritability in 0.3%, so they are yours to set."),
      rows)
}

#' What the researcher typed, keyed by answer_field. Blanks are left out so they keep their default.
collect_sim_answers <- function(input, d) {
  q <- sim_questions(d)
  if (is.null(q)) return(NULL)
  out <- list()
  for (i in seq_len(nrow(q))) {
    f <- q$answer_field[i]
    v <- tryCatch(input[[sim_q_id(f)]], error = function(e) NULL)
    if (!is.null(v) && length(v) == 1 && nzchar(trimws(as.character(v)))) out[[f]] <- trimws(as.character(v))
  }
  if (length(out)) out else NULL
}

#' Write them into study_spec.json. Returns a message to show, or NULL when there was nothing to write.
#' simitall_answer() stops on input it cannot type ("many" for a guide count), which is the point: the
#' researcher is told rather than the value being quietly dropped back to a default.
apply_sim_answers <- function(d, answers) {
  if (is.null(answers) || !length(answers)) return(NULL)
  if (is.null(getFromNamespace0("simitall_answer"))) {
    return("This Simitall is older than 483d2b7 and cannot take answers; rebuild simitall.tar.gz.")
  }
  err <- tryCatch({ simitall::simitall_answer(d, answers); NULL }, error = function(e) conditionMessage(e))
  if (!is.null(err)) paste("Simitall could not read an answer:", err) else NULL
}
