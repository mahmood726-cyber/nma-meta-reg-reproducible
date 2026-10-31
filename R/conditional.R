# Source from the repository root. Input is a corpus entry or an exact ID
# from data/corpus.json. No files are written by conditional_fit().
source("R/reference.R")

conditional_fit <- function(input, method, ref, tau2) {
  check_versions()
  if (is.character(input)) {
    stopifnot(length(input) == 1L)
    inputs <- read_corpus("data/corpus.json")
    ids <- vapply(inputs, `[[`, "", "id")
    if (!input %in% ids) stop("Unknown corpus input: ", input)
    input <- inputs[[match(input, ids)]]
  }
  input$rows <- rows_frame(input$rows)
  input$treatments <- unlist(input$treatments, use.names = FALSE)
  stopifnot(method %in% c("REML", "ML"))
  # fit_record passes sigma2 through netmetareg's ... to rma.mv, verifies
  # exact fixation, and extracts the same quantities and same-method logLik.
  fit_record(input, method, ref, tau2 = tau2)
}
