# Shared archive validation and report helpers; source from the archive root.
source('R/io.R')
source('R/compare.R')

read_gate_json <- function(path) {
  if (!file.exists(path)) stop('Required archive file is missing: ', path)
  jsonlite::fromJSON(path, simplifyVector = FALSE)
}

# Check names/shape as well as every numeric leaf; no relative-tolerance
# averaging (all.equal) and no loss of precision through formatted values.
assert_reference_equal <- function(fresh, archived, path = 'reference') {
  if (is.numeric(fresh) && is.numeric(archived)) {
    if (length(fresh) != length(archived) ||
        any(!is.finite(fresh)) || any(!is.finite(archived)) ||
        any(abs(fresh - archived) > 1e-12))
      stop('Reference numeric mismatch at ', path)
  } else if (is.list(fresh) && is.list(archived)) {
    if (length(fresh) != length(archived) ||
        !identical(names(fresh), names(archived)))
      stop('Reference structure mismatch at ', path)
    for (i in seq_along(fresh))
      assert_reference_equal(fresh[[i]], archived[[i]],
        paste0(path, '/', if (is.null(names(fresh))) i else names(fresh)[i]))
  } else if (!identical(fresh, archived)) {
    stop('Reference value/class mismatch at ', path)
  }
  invisible(TRUE)
}

fresh_reference <- function(inputs, out) {
  records <- list()
  for (input in inputs) {
    cat(sprintf('reference input=%s configurations=%d\n',
                input$id, 3L * length(input$treatments)))
    flush.console()
    records <- c(records, reference_records(list(input))$records)
  }
  stopifnot(!anyDuplicated(names(records)), length(records) > 0L)
  records <- records[sort(names(records))]
  write_json_exact(list(records = records, informative_only = FALSE), out)
  records
}

max_difference <- function(x) {
  x <- x[!is.na(x)]
  if (length(x)) max(x) else NA_real_
}

tolerance_label <- function(x) {
  # ", " separator: build_docx_p1617.js splits tolerance sets on commas.
  paste(format(sort(unique(x)), scientific = TRUE, trim = TRUE), collapse = ', ')
}

summarise_checks <- function(checks) {
  if (!nrow(checks)) stop('Cannot summarise an empty gate.')
  rows <- lapply(sort(unique(checks$quantity)), function(q) {
    d <- checks[checks$quantity == q, , drop = FALSE]
    data.frame(quantity = q, checks = nrow(d), passed = sum(d$pass),
      max_diff = max_difference(d$diff), tolerance = tolerance_label(d$tol))
  })
  do.call(rbind, rows)
}

write_gate_csv <- function(x, path) {
  dir.create(dirname(path), recursive = TRUE, showWarnings = FALSE)
  old <- options(digits = 17)
  on.exit(options(old))
  write.csv(x, path, row.names = FALSE, na = 'NA')
  invisible(path)
}

print_gate_counts <- function(variant, checks) {
  cat(sprintf('%s: %d/%d checks pass\n', variant, sum(checks$pass), nrow(checks)))
  eligible <- which(!is.na(checks$diff) & checks$kind != 'optimality')
  if (length(eligible)) {
    i <- eligible[which.max(checks$diff[eligible])]
    cat(sprintf('%s: largest normalised difference %.17g (%s, %s, %s)\n',
      variant, checks$diff[i], checks$key[i], checks$quantity[i], checks$treatment[i]))
  } else cat(variant, ': largest normalised difference NA\n', sep = '')
}
