# Run all scripts from the repository root with Rscript --no-environ.
check_versions <- function() {
  expected <- c(netmeta = "3.7.0", meta = "8.5.0", metafor = "5.2.1",
                metadat = "1.6.0", jsonlite = "2.0.0")
  cat(".libPaths():\n")
  print(.libPaths())
  actual <- vapply(names(expected), function(p) as.character(packageVersion(p)), "")
  print(c(R = as.character(getRversion()), actual))
  if (getRversion() != numeric_version("4.6.0") || !identical(actual, expected))
    stop("Pinned R/package versions do not match PREREG.md.")
  locale <- Sys.setlocale("LC_COLLATE", "C")
  stopifnot(identical(locale, "C"), identical(Sys.getlocale("LC_COLLATE"), "C"),
            identical(sort(c("b", "B", "a", "_", "A")), c("A", "B", "_", "a", "b")))
  invisible(c(R = as.character(getRversion()), actual))
}
