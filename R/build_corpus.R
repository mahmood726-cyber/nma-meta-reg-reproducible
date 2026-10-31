# Usage: Rscript --no-environ R/build_corpus.R
# Small build: ... --only example.builtin --out-dir data/smoke
# This constructs inputs only; it never fits a network.
source("R/versions.R")
source("R/io.R")

corpus_ids <- function() {
  c("baker2009", "hasselblad1998",
    paste0("linde2015.", c("resp", "remi", "loss", "loss.ae", "ae")),
    "linde2016.netmeta", "linde2016.metadat", "smokingcessation.rob",
    "probe.constcov", "probe.disconnected", "example.builtin")
}

load_dataset <- function(package, name) {
  e <- new.env(parent = emptyenv())
  utils::data(list = name, package = package, envir = e)
  if (!exists(name, e, inherits = FALSE)) stop("Dataset unavailable: ", name)
  get(name, e, inherits = FALSE)
}

builtin_rows <- function() {
  html <- paste(readLines("app/original/nma-meta-reg/index.html", warn = FALSE),
                collapse = "\n")
  pattern <- '<textarea\\b[^>]*\\bid="src"[^>]*>([\\s\\S]*?)</textarea>'
  matches <- regmatches(html, regexec(pattern, html, perl = TRUE))[[1]]
  stopifnot(length(matches) == 2L)
  d <- read.csv(text = matches[2], header = FALSE, strip.white = TRUE,
                col.names = c("studlab", "trtA", "trtB", "TE", "seTE", "covariate"),
                colClasses = c(rep("character", 3), rep("numeric", 3)))
  stopifnot(nrow(d) == 10L)
  data.frame(studlab = d$studlab, treat1 = d$trtB, treat2 = d$trtA,
             TE = d$TE, seTE = d$seTE, covariate = d$covariate)
}

pair_key <- function(study, a, b) {
  paste(study, pmin(as.character(a), as.character(b)),
        pmax(as.character(a), as.character(b)), sep = "\034")
}

potential_pairs <- function(arms) {
  blocks <- split(arms, arms$studlab)
  ans <- lapply(blocks, function(d) {
    stopifnot(!anyDuplicated(d$treatment))
    if (nrow(d) < 2L) return(NULL)
    ij <- combn(seq_len(nrow(d)), 2)
    data.frame(studlab = d$studlab[ij[1, ]],
               treat1 = d$treatment[ij[1, ]], treat2 = d$treatment[ij[2, ]],
               event1 = d$event[ij[1, ]], event2 = d$event[ij[2, ]],
               n1 = d$n[ij[1, ]], n2 = d$n[ij[2, ]])
  })
  do.call(rbind, ans)
}

# Return both the serialized contrast input and the untouched arm information
# in a pairwise object, for the separate informative reference.
prepare_input <- function(id) {
  stopifnot(id %in% corpus_ids())
  pairwise <- get("pairwise", envir = asNamespace("netmeta"), inherits = TRUE)
  pw <- NULL
  arms <- NULL
  warnings <- character()
  covname <- "year"
  study_column <- "id"
  source_unit <- "arm"
  kind <- "included"

  if (id == "probe.constcov") {
    out <- prepare_input("baker2009")
    out$input$id <- id
    out$input$source <- "baker2009 contrast rows; year set to 2000"
    out$input$rows$covariate <- rep(2000, nrow(out$input$rows))
    out$row_ledger$id <- id
    out$dataset_ledger$id <- id
    out$dataset_ledger$status <- "probe"
    out$dataset_ledger$source <- out$input$source
    out$pairwise <- NULL
    return(out)
  }

  if (id %in% c("example.builtin", "probe.disconnected")) {
    d <- builtin_rows()
    source <- "app/original/nma-meta-reg/index.html textarea#src"
    kind <- "example"
    if (id == "probe.disconnected") {
      # App A=D, B=E maps to R treat1=E, treat2=D.
      d <- rbind(d, data.frame(studlab = c("S11", "S12"), treat1 = "E",
                              treat2 = "D", TE = c(-0.2, -0.1),
                              seTE = c(0.1, 0.12), covariate = c(50, 60)))
      source <- paste(source, "plus isolated D/E studies S11 and S12")
      kind <- "probe"
    }
    supplied <- nrow(d)
    study_column <- "studyId"
    covname <- "covariate"
    source_unit <- "contrast"
  } else if (id == "linde2016.netmeta") {
    raw <- load_dataset("netmeta", "Linde2016")
    d <- data.frame(studlab = as.character(raw$id), treat1 = raw$treat1,
                    treat2 = raw$treat2, TE = raw$lnOR, seTE = raw$selnOR,
                    covariate = as.double(raw$year))
    source <- "netmeta::Linde2016 (supplied lnOR/selnOR)"
    supplied <- nrow(raw)
    source_unit <- "contrast"
  } else {
    if (id == "baker2009") {
      raw <- load_dataset("netmeta", "Baker2009")
      source <- "netmeta::Baker2009"
      study_column <- if ("id" %in% names(raw)) "id" else "study"
      arms <- data.frame(studlab = as.character(raw[[study_column]]),
                         treatment = raw$treatment, event = raw$exac, n = raw$total)
      covariate <- raw$year
      make_pw <- function() pairwise(treat = raw$treatment, event = raw$exac,
                                    n = raw$total, studlab = raw[[study_column]],
                                    data = raw, sm = "OR")
    } else if (id == "hasselblad1998") {
      raw <- load_dataset("metadat", "dat.hasselblad1998")
      source <- "metadat::dat.hasselblad1998"
      study_column <- "study"
      arms <- data.frame(studlab = as.character(raw$study),
                         treatment = raw$trt, event = raw$xi, n = raw$ni)
      covariate <- raw$year
      make_pw <- function() pairwise(treat = trt, event = xi, n = ni,
                                    studlab = study, data = raw, sm = "OR")
    } else if (id == "linde2016.metadat") {
      raw <- load_dataset("metadat", "dat.linde2016")
      source <- "metadat::dat.linde2016"
      arms <- data.frame(studlab = as.character(raw$id),
                         treatment = raw$int, event = raw$resp, n = raw$n)
      covariate <- raw$year
      make_pw <- function() pairwise(treat = int, event = resp, n = n,
                                    studlab = id, data = raw, sm = "OR")
    } else {
      source_unit <- "study (wide arms)"
      if (id == "smokingcessation.rob") {
        raw <- load_dataset("netmeta", "smokingcessation")
        stopifnot(nrow(raw) == 24L)
        raw$rob <- rep(1:2, 12)
        source <- "netmeta::smokingcessation; fictitious rob from netmetareg help"
        covname <- "rob"
        study_column <- "row number (pairwise default)"
        study <- as.character(seq_len(nrow(raw)))
        tcols <- paste0("treat", 1:3)
        ecols <- paste0("event", 1:3)
        make_pw <- function() pairwise(list(treat1, treat2, treat3),
                                      event = list(event1, event2, event3),
                                      n = list(n1, n2, n3), data = raw, sm = "OR")
      } else {
        raw <- load_dataset("netmeta", "Linde2015")
        outcome <- sub("^linde2015\\.", "", id)
        source <- paste0("netmeta::Linde2015; outcome=", outcome)
        study <- as.character(raw$id)
        tcols <- paste0("treatment", 1:3)
        ecols <- paste0(outcome, 1:3)
        make_pw <- function() pairwise(treat = unname(as.list(raw[tcols])),
                                      event = unname(as.list(raw[ecols])),
                                      n = list(raw$n1, raw$n2, raw$n3),
                                      studlab = raw$id, data = raw, sm = "OR")
      }
      stopifnot(!anyDuplicated(study))
      arms <- do.call(rbind, lapply(1:3, function(j) {
        data.frame(studlab = study, treatment = raw[[tcols[j]]],
                   event = raw[[ecols[j]]], n = raw[[paste0("n", j)]],
                   covariate = raw[[covname]])
      }))
      arms <- arms[!is.na(arms$treatment) & nzchar(arms$treatment), , drop = FALSE]
      covariate <- arms$covariate
    }
    supplied <- nrow(raw)
    assert_study_covariate(arms$studlab, covariate)
    if (any(grepl(",", arms$treatment, fixed = TRUE)))
      stop("Treatment label contains a comma.")
    covmap <- setNames(as.double(covariate), arms$studlab)
    pw <- withCallingHandlers(make_pw(), warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
    pw$studlab <- as.character(pw$studlab)
    pw$covariate <- unname(covmap[match(pw$studlab, names(covmap))])
    d <- data.frame(studlab = pw$studlab, treat1 = as.character(pw$treat1),
                    treat2 = as.character(pw$treat2), TE = as.double(pw$TE),
                    seTE = as.double(pw$seTE), covariate = pw$covariate)
  }

  assert_study_covariate(d$studlab, d$covariate)
  if (anyNA(d[c("treat1", "treat2")]) ||
      any(!nzchar(c(d$treat1, d$treat2))) ||
      any(grepl(",", c(d$treat1, d$treat2), fixed = TRUE)))
    stop("Missing/empty treatment label or treatment label containing a comma.")
  after_pairwise <- nrow(d)
  valid <- is.finite(d$TE) & is.finite(d$seTE) & d$seTE > 0
  if (is.null(arms)) {
    # Supplied contrast data must be used exactly as distributed.
    stopifnot(all(valid))
    candidates <- d[c("studlab", "treat1", "treat2")]
  } else {
    candidates <- potential_pairs(arms)
  }
  dk <- pair_key(d$studlab, d$treat1, d$treat2)
  ck <- pair_key(candidates$studlab, candidates$treat1, candidates$treat2)
  stopifnot(!anyDuplicated(dk), !anyDuplicated(ck), all(dk %in% ck))
  m <- match(ck, dk)
  kept <- !is.na(m) & ck %in% dk[valid]
  reason <- rep("", length(ck))
  reason[!kept] <- "pairwise default omitted contrast or returned non-finite TE/seTE"
  if (!is.null(arms)) {
    missing <- !complete.cases(candidates[c("event1", "event2", "n1", "n2")])
    zero <- !missing & candidates$event1 == 0 & candidates$event2 == 0
    all_event <- !missing & candidates$event1 == candidates$n1 &
      candidates$event2 == candidates$n2
    reason[!kept & missing] <- "missing outcome or sample size"
    reason[!kept & zero] <- "both arms have zero events (pairwise defaults)"
    reason[!kept & all_event] <- "both arms have all events (pairwise defaults)"
  }
  ledger <- data.frame(id = id, supplied_rows = supplied, source_unit = source_unit,
                       rows_after_pairwise = after_pairwise, used_rows = sum(valid),
                       candidate_row = seq_len(nrow(candidates)),
                       studlab = candidates$studlab, treat1 = candidates$treat1,
                       treat2 = candidates$treat2, pairwise_row = m,
                       dropped = !kept, why = reason)
  d <- d[valid, , drop = FALSE]
  rownames(d) <- NULL
  stopifnot(nrow(d) > 0L, sum(kept) == nrow(d))
  if (!is.null(pw)) pw <- pw[valid, , drop = FALSE]
  input <- list(id = id, source = source, sm = "OR", covariate_name = covname,
                rows = d, treatments = sort(unique(c(d$treat1, d$treat2))),
                supplied_rows = supplied, used_rows = nrow(d))
  dataset <- data.frame(id = id, status = kind, source = source,
                        covariate_name = covname, study_label = study_column,
                        source_unit = source_unit, supplied_rows = supplied,
                        candidate_contrasts = nrow(candidates),
                        rows_after_pairwise = after_pairwise, used_rows = nrow(d),
                        dropped = sum(!kept), reason = "",
                        warnings = paste(unique(warnings), collapse = " | "))
  list(input = input, pairwise = pw, row_ledger = ledger, dataset_ledger = dataset)
}

excluded_datasets <- function() {
  no_cov <- c("Dogliotti2014", "Dong2013", "Franchini2012", "parkinson",
              "Gurusamy2011", "Senn2013", "Stowe2010", "Woods2010", "pagliaro1992")
  ids <- c(no_cov, "dietaryfat", "lopez2019")
  data.frame(id = ids, status = "excluded", source = ids, covariate_name = "",
             study_label = "", source_unit = "", supplied_rows = NA_integer_,
             candidate_contrasts = NA_integer_, rows_after_pairwise = NA_integer_,
             used_rows = NA_integer_, dropped = NA_integer_,
             reason = c(rep("no study-level covariate column", length(no_cov)),
                        "person-years are arm level",
                        "only arm-level delivery features; scale has >2 factor levels"),
             warnings = "")
}

build_corpus <- function(only = NULL, out_dir = "data") {
  check_versions()
  started <- proc.time()[["elapsed"]]
  ids <- select_ids(corpus_ids(), only)
  prepared <- lapply(ids, prepare_input)
  inputs <- lapply(prepared, function(x) {
    input <- x$input
    input$rows <- frame_rows(input$rows)
    input$treatments <- I(input$treatments)
    input
  })
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  write_json_exact(inputs, file.path(out_dir, "corpus.json"))
  ledger <- do.call(rbind, lapply(prepared, `[[`, "row_ledger"))
  datasets <- rbind(do.call(rbind, lapply(prepared, `[[`, "dataset_ledger")),
                    excluded_datasets())
  write.csv(ledger, file.path(out_dir, "row-ledger.csv"), row.names = FALSE, na = "")
  write.csv(datasets, file.path(out_dir, "dataset-ledger.csv"), row.names = FALSE, na = "")
  cat(sprintf("corpus inputs=%d contrast_rows=%d dropped_contrasts=%d runtime=%.3fs\n",
              length(inputs), sum(vapply(inputs, `[[`, 0, "used_rows")),
              sum(ledger$dropped), proc.time()[["elapsed"]] - started))
  invisible(inputs)
}

if (sys.nframe() == 0L) {
  opt <- parse_options(commandArgs(trailingOnly = TRUE),
                       list(only = NULL, `out-dir` = "data"))
  build_corpus(opt$only, opt[["out-dir"]])
}
