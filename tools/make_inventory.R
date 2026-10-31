# Rscript --no-environ tools/make_inventory.R
# Run last, after all reviewer-generated outputs and expected counts exist.
# JSON format: {'files': {'relative/path': 'lowercase SHA-256', ...}}.
source('R/io.R')

archive_files <- function() {
  # Walk explicitly so excluded trees are never traversed, even if enormous.
  walk <- function(directory = '.') {
    entries <- list.files(directory, all.files = TRUE, full.names = TRUE,
                          no.. = TRUE)
    entries <- sub('^[.]/', '', entries)
    entries <- entries[!entries %in% c('.git', '.validate-work', 'SOURCE_SHA256.json')]
    out <- character()
    for (entry in entries) {
      link <- Sys.readlink(entry)
      if (!is.na(link) && nzchar(link)) stop('Archive symlink is not supported: ', entry)
      info <- file.info(entry)
      if (is.na(info$isdir)) stop('Cannot stat archive entry: ', entry)
      if (info$isdir) out <- c(out, walk(entry)) else out <- c(out, entry)
    }
    out
  }
  sort(walk())
}

sha256_file <- function(path) {
  # Base R (tools::sha256sum, R >= 4.5): no unpinned package needed.
  value <- unname(tools::sha256sum(path))
  if (!grepl('^[0-9a-f]{64}$', value)) stop('Invalid SHA-256 for ', path)
  value
}

make_inventory <- function() {
  files <- archive_files()
  hashes <- setNames(lapply(files, sha256_file), files)
  write_json_exact(list(files = hashes), 'SOURCE_SHA256.json')
  cat(sprintf('Written: SOURCE_SHA256.json (%d files)\n', length(files)))
  invisible(hashes)
}

check_inventory <- function() {
  if (!file.exists('SOURCE_SHA256.json')) stop('Missing SOURCE_SHA256.json.')
  inventory <- jsonlite::fromJSON('SOURCE_SHA256.json', simplifyVector = FALSE)
  hashes <- inventory$files
  if (!is.list(hashes) || !length(hashes) || is.null(names(hashes)) ||
      anyNA(names(hashes)) || anyDuplicated(names(hashes)))
    stop('Malformed SHA-256 inventory.')
  actual <- archive_files()
  missing <- setdiff(names(hashes), actual)
  extra <- setdiff(actual, names(hashes))
  if (length(missing) || length(extra))
    stop('Inventory coverage mismatch. Missing files: ', paste(missing, collapse = ', '),
         '; unlisted files: ', paste(extra, collapse = ', '))
  for (file in actual) {
    expected <- hashes[[file]]
    if (!is.character(expected) || length(expected) != 1L ||
        !grepl('^[0-9a-f]{64}$', expected) ||
        !identical(sha256_file(file), expected))
      stop('SHA-256 mismatch: ', file)
  }
  cat(sprintf('SHA-256 inventory: %d/%d files match\n', length(actual), length(actual)))
  invisible(TRUE)
}

if (sys.nframe() == 0L) make_inventory()
