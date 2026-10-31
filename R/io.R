# Shared I/O and invariants; all writes stay under this repository.
assert_study_covariate <- function(studlab, covariate) {
  stopifnot(length(studlab) == length(covariate), !anyNA(studlab),
            is.numeric(covariate), all(is.finite(covariate)))
  values <- split(covariate, as.character(studlab))
  if (any(vapply(values, function(x) length(unique(x)) != 1L, logical(1))))
    stop("Covariate is not constant within study.")
  invisible(TRUE)
}

# Compare actual doubles, not formatted strings or rounded tolerances.
assert_double_roundtrip <- function(x) {
  if (is.numeric(x)) {
    x <- as.double(x)
    if (any(!is.finite(x))) stop("Cannot serialize a non-finite numeric result.")
    # digits = NA is only 15 significant digits in jsonlite; I(17) round-trips every double.
    back <- jsonlite::fromJSON(jsonlite::toJSON(x, digits = I(17)))
    stopifnot(identical(x, as.double(back)))
  } else if (is.list(x)) {
    invisible(lapply(x, assert_double_roundtrip))
  }
  invisible(TRUE)
}

numeric_leaves <- function(x) {
  if (is.numeric(x)) return(as.double(x))
  if (is.list(x)) return(unlist(lapply(x, numeric_leaves), use.names = FALSE))
  numeric()
}

write_json_exact <- function(x, path) {
  assert_double_roundtrip(x)
  encoded <- jsonlite::toJSON(x, digits = I(17), auto_unbox = TRUE,
                             dataframe = "rows", pretty = TRUE, null = "null")
  decoded <- jsonlite::fromJSON(encoded, simplifyVector = FALSE)
  stopifnot(identical(as.double(numeric_leaves(x)),
                      as.double(numeric_leaves(decoded))))
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  writeLines(encoded, path, useBytes = TRUE)
  invisible(path)
}

# Frames must become row lists before recursive numeric round-trip validation:
# JSON dataframe records are traversed by row, whereas R frames are column lists.
frame_rows <- function(d) {
  unname(lapply(seq_len(nrow(d)), function(i) as.list(d[i, , drop = FALSE])))
}

rows_frame <- function(rows) {
  if (is.data.frame(rows)) return(rows)
  stopifnot(length(rows) > 0L)
  d <- do.call(rbind, lapply(rows, as.data.frame, stringsAsFactors = FALSE))
  rownames(d) <- NULL
  d
}

read_corpus <- function(path) {
  inputs <- jsonlite::fromJSON(path, simplifyVector = FALSE)
  ids <- vapply(inputs, `[[`, "", "id")
  stopifnot(!anyDuplicated(ids))
  lapply(inputs, function(input) {
    input$rows <- rows_frame(input$rows)
    input$treatments <- unlist(input$treatments, use.names = FALSE)
    input
  })
}

parse_options <- function(args, defaults) {
  while (length(args)) {
    if (length(args) < 2L || !startsWith(args[1], "--"))
      stop("Options must be --name value pairs.")
    name <- substring(args[1], 3L)
    if (!name %in% names(defaults)) stop("Unknown option: ", args[1])
    defaults[[name]] <- args[2]
    args <- args[-c(1L, 2L)]
  }
  defaults
}

select_ids <- function(ids, only = NULL) {
  if (is.null(only)) return(ids)
  selected <- strsplit(only, ",", fixed = TRUE)[[1]]
  if (anyDuplicated(selected) || !all(selected %in% ids))
    stop("--only must name distinct, exact input IDs.")
  ids[ids %in% selected]
}

print_summary <- function(label, inputs, records, started) {
  classes <- vapply(records, `[[`, "", "class")
  counts <- table(factor(classes, levels = c("FIT", "REFUSE", "REDUCED")))
  memory <- gc()
  cat(sprintf("%s inputs=%d configurations=%d FIT=%d REFUSE=%d REDUCED=%d runtime=%.3fs gc_max_Ncells_MiB=%.1f gc_max_Vcells_MiB=%.1f\n",
              label, inputs, length(records), counts[1], counts[2], counts[3],
              proc.time()[["elapsed"]] - started, memory[1, 6], memory[2, 6]))
}
