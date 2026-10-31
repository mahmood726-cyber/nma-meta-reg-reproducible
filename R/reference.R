# Usage: Rscript --no-environ R/reference.R
# Smoke subset: ... --corpus data/smoke/corpus.json --only example.builtin
#                   --out-dir results/smoke
# Output: {records: {"input|method|reference": record}, informative_only: boolean}.
source("R/versions.R")
source("R/io.R")
source("R/build_corpus.R")

validate_input <- function(input) {
  d <- rows_frame(input$rows)
  required <- c("studlab", "treat1", "treat2", "TE", "seTE", "covariate")
  stopifnot(all(required %in% names(d)), nrow(d) == input$used_rows,
            input$sm == "OR", all(is.finite(d$TE)), all(is.finite(d$seTE)),
            all(d$seTE > 0), !anyNA(d[c("treat1", "treat2")]))
  d$studlab <- as.character(d$studlab)
  d$treat1 <- as.character(d$treat1)
  d$treat2 <- as.character(d$treat2)
  d$covariate <- as.double(d$covariate)
  stopifnot(!any(grepl(",", c(d$treat1, d$treat2), fixed = TRUE)),
            identical(unlist(input$treatments, use.names = FALSE),
                      sort(unique(c(d$treat1, d$treat2)))))
  assert_study_covariate(d$studlab, d$covariate)
  d
}

# Use contrmat itself to identify its columns by their actual +/-1 design.
# This handles abbreviations, spaces, punctuation, and make.names changes
# without guessing or mapping coefficients by their positional order.
treatment_mapping <- function(res) {
  original <- res$.netmeta$trts
  abbreviated <- res$.netmeta$trts.abbr
  internal <- gsub(" ", "_", abbreviated, fixed = TRUE)
  stopifnot(length(original) == length(internal), !anyDuplicated(original),
            !anyDuplicated(internal))
  d <- res$data[c("treat1", "treat2")]
  design <- metafor::contrmat(d, grp1 = "treat1", grp2 = "treat2")
  columns <- setdiff(names(design), names(d))
  stopifnot(length(columns) == length(original))
  mapped <- vapply(internal, function(label) {
    wanted <- as.numeric(d$treat1 == label) - as.numeric(d$treat2 == label)
    matches <- columns[vapply(design[columns], function(x)
      identical(as.double(x), wanted), logical(1))]
    if (length(matches) != 1L) stop("Treatment/design-column mapping is not bijective.")
    matches
  }, "")
  stopifnot(!anyDuplicated(mapped))
  data.frame(original = as.character(original), abbreviated = abbreviated,
             internal = internal, column = unname(mapped))
}

used_fit_data <- function(res, input, arm) {
  used <- res$data
  covname <- res$.netmeta$covar.name
  stopifnot(identical(covname, "covariate"), nrow(used) == res$k,
            length(used[[covname]]) == res$k)
  if (!is.null(res$not.na)) stopifnot(all(res$not.na))
  input_rows <- rows_frame(input$rows)
  assert_study_covariate(used$studlab, used[[covname]])
  expected <- input_rows$covariate[match(as.character(used$studlab),
                                        as.character(input_rows$studlab))]
  stopifnot(identical(as.double(used[[covname]]), as.double(expected)))
  if (!arm) {
    # A pairwise object's n/event columns must never leak into the gated fit.
    expected_v <- diag(used$seTE^2, nrow = nrow(used))
    stopifnot(isTRUE(all.equal(unname(as.matrix(res$V)), expected_v,
                              tolerance = 0, check.attributes = FALSE)))
  }
  used
}

extract_record <- function(res, input, method, ref, arm = FALSE, shift = 0) {
  mapping <- treatment_mapping(res)
  stopifnot(setequal(mapping$original, input$treatments))
  used <- used_fit_data(res, input, arm)
  covname <- res$.netmeta$covar.name
  trts <- input$treatments[input$treatments != ref]
  columns <- mapping$column[match(trts, mapping$original)]
  expected <- c(columns, paste0(columns, ":", covname))
  b <- stats::coef(res)
  raw_names <- names(b)
  # rma.mv's formula quotes interaction column names; remove only wrapping
  # backticks, never punctuation from the treatment labels themselves.
  coefficient_names <- sub("^`(.*)`$", "\\1", raw_names)
  stopifnot(!anyDuplicated(coefficient_names), !anyDuplicated(expected))
  base <- list(id = input$id, method = method, ref = ref,
               treatments = I(input$treatments), covariate_name = input$covariate_name,
               model_covariate_name = covname)
  if (!all(expected %in% coefficient_names)) {
    return(c(base, list(class = "REDUCED",
                        message = "Fit omits one or more of the expected 2p coefficients.",
                        expected_coefficients = I(expected),
                        coefficients = I(coefficient_names),
                        missing_coefficients = I(setdiff(expected, coefficient_names)),
                        treatment_map = frame_rows(mapping))))
  }
  stopifnot(length(b) == 2L * length(trts), res$p == length(b),
            setequal(expected, coefficient_names))
  V <- stats::vcov(res)
  stopifnot(identical(rownames(V), raw_names), identical(colnames(V), raw_names))
  names(b) <- coefficient_names
  dimnames(V) <- list(coefficient_names, coefficient_names)
  # PREREG amendment A5: the model covariate may be the data covariate minus an integer `shift`;
  # every quantity is reported on the data scale (d0 at data covariate 0, dbar at the data-scale mean).
  xbar_model <- mean(used[[covname]])
  xbar <- xbar_model + shift
  z <- stats::qnorm(0.975)
  interval <- function(est, se) {
    stopifnot(is.finite(est), is.finite(se), se >= 0)
    list(est = unname(est), se = unname(se),
         lo = unname(est - z * se), hi = unname(est + z * se))
  }
  at <- function(dname, gname, x) {
    contrast <- setNames(rep(0, length(b)), names(b))
    contrast[dname] <- 1
    contrast[gname] <- x
    variance <- as.numeric(crossprod(contrast, V %*% contrast))
    stopifnot(is.finite(variance), variance >= 0)
    interval(as.numeric(crossprod(contrast, b)), sqrt(variance))
  }
  per_treatment <- setNames(lapply(seq_along(trts), function(i) {
    dname <- columns[i]
    gname <- paste0(dname, ":", covname)
    list(d0 = if (shift == 0) interval(b[dname], res$se[match(dname, coefficient_names)])
              else at(dname, gname, -shift),
         gamma = interval(b[gname], res$se[match(gname, coefficient_names)]),
         dbar = at(dname, gname, xbar_model))
  }), trts)
  # netmetareg's random = ~ factor(comparison) | studlab is an inner|outer (CS) term:
  # its variance is rma.mv's tau2 (sigma2 is for ~ 1 | id terms and is 0 here).
  if (method != "FE")
    stopifnot(length(res$sigma2) == 0L || all(res$sigma2 == 0), isTRUE(res$withG),
              identical(res$struct[1], "CS"), isTRUE(all.equal(res$rho, 0.5)))
  tau2 <- if (method == "FE") 0 else res$tau2
  stopifnot(length(tau2) == 1L, is.finite(tau2), tau2 >= 0)
  used_rows <- data.frame(studlab = as.character(used$studlab),
                          treat1 = mapping$original[match(used$treat1, mapping$internal)],
                          treat2 = mapping$original[match(used$treat2, mapping$internal)])
  stopifnot(!anyNA(used_rows))
  c(base, list(class = "FIT", perTreatment = per_treatment, tau2 = unname(tau2),
               k = res$k, QE = res$QE, QEdf = res$k - res$p, xbar = xbar, covariate_shift = shift,
               logLik = as.numeric(stats::logLik(res)),
               used_rows = frame_rows(used_rows), treatment_map = frame_rows(mapping)))
}

# PREREG amendment A2. netmetareg 3.7-0 removes the reference column by comparing the treatment label
# with contrmat() column names, which make.names() alters (e.g. "Low-dose SARI" -> "Low.dose_SARI");
# the reference column then stays in the model and rma.mv silently drops another treatment, so the
# coefficients refer to a different reference. Contrast-level fits therefore pass netmeta order-preserving
# syntactic codes T01, T02, ... assigned in C order of the labels with " " replaced by "_" (the order
# netmetareg's multi-arm baseline rule uses), and every label in the record is mapped back.
# options(p28.code_labels = FALSE) reproduces the raw-label behaviour (results/reference-rawlabels.json).
label_codes <- function(labels) {
  ord <- labels[order(gsub(" ", "_", labels, fixed = TRUE), method = "radix")]
  setNames(sprintf("T%02d", seq_along(ord)), ord)
}

decode_record <- function(x, back) {
  if (is.list(x)) {
    nm <- names(x)
    out <- lapply(x, decode_record, back = back)
    if (!is.null(nm)) names(out) <- ifelse(nm %in% names(back), back[nm], nm)
    attributes(out) <- c(attributes(out)[setdiff(names(attributes(out)), "names")],
                         if (!is.null(nm)) list(names = names(out)))
    if (inherits(x, "AsIs")) class(out) <- class(x)
    return(out)
  }
  if (is.character(x)) {
    keep <- attributes(x)
    # whole labels and coefficient names such as "T03:covariate"
    y <- vapply(unclass(x), function(s) {
      code <- sub("^(T[0-9]{2})(:.*)?$", "\\1", s)
      if (grepl("^T[0-9]{2}(:.*)?$", s) && code %in% names(back))
        s <- paste0(back[[code]], substring(s, nchar(code) + 1L))
      s
    }, "", USE.NAMES = FALSE)
    attributes(y) <- keep
    return(y)
  }
  x
}

fit_record <- function(input, method, ref, tau2 = NULL, pairwise_input = NULL) {
  if (!is.null(pairwise_input) || !isTRUE(getOption("p28.code_labels", TRUE)))
    return(fit_record_raw(input, method, ref, tau2, pairwise_input))
  codes <- label_codes(input$treatments)
  back <- setNames(names(codes), unname(codes))
  coded <- input
  rows <- rows_frame(input$rows)
  rows$treat1 <- unname(codes[as.character(rows$treat1)])
  rows$treat2 <- unname(codes[as.character(rows$treat2)])
  # PREREG amendment A5: covariates such as publication year (~2000) make netmetareg's uncentred design
  # ill-conditioned; R then carries ~1e-8 relative error in closed-form FE results and its REML/ML optimum
  # varies by ~1e-5 across equivalent references. The gated fit uses covariate - shift (an integer near the
  # mean: a pure reparametrisation, exact in floating point for integer-valued covariates) and reports on
  # the data scale. options(p28.shift_covariate = FALSE) reproduces the unshifted fit.
  shift <- if (isTRUE(getOption("p28.shift_covariate", TRUE))) round(mean(rows$covariate)) else 0
  rows$covariate <- rows$covariate - shift
  coded$rows <- rows
  coded$treatments <- sort(unname(codes))
  rec <- fit_record_raw(coded, method, unname(codes[ref]), tau2, NULL, shift = shift)
  rec <- decode_record(rec, back)
  rec$ref <- ref
  rec$treatments <- I(input$treatments)
  rec$label_codes <- as.list(codes)
  rec
}

# PREREG amendment A6 (revised). rma.mv's default nlminb stop leaves tau2 ~1e-7..1e-5 (relative) from the optimum, and
# tighter optimiser settings either fail to converge (nlminb) or stop elsewhere (nlm). Starting from netmetareg's own
# estimate t0, the score d logLik / d tau2 is computed by central differences of rma.mv's log-likelihood at FIXED tau2
# on netmetareg's own model frame (yi, V, X, data, random = ~ factor(comparison) | studlab, rho = 0.5), and its root
# is found with uniroot; tau2 = 0 is kept when the one-sided score at 0 is <= 0. The reconstruction is asserted to
# reproduce netmetareg's coefficients and log-likelihood at t0. The final record is netmetareg refitted at the root.
polish_tau2 <- function(res, method) {
  t0 <- as.numeric(res$tau2)
  refit <- function(t) metafor::rma.mv(yi = res$yi, V = res$V, mods = res$X, intercept = FALSE,
                                       random = ~ factor(comparison) | studlab, rho = 0.5, data = res$data,
                                       method = method, tau2 = t)
  evals <- 0L
  ll <- function(t) { evals <<- evals + 1L; as.numeric(stats::logLik(refit(t))) }
  chk <- refit(t0)
  stopifnot(isTRUE(all.equal(unname(stats::coef(chk)), unname(stats::coef(res)), tolerance = 1e-10)),
            abs(as.numeric(stats::logLik(chk)) - as.numeric(stats::logLik(res))) <= 1e-9)
  ll0 <- as.numeric(stats::logLik(res))
  score <- function(t) { h <- max(1e-9, 1e-4 * t); if (t - h < 0) (ll(t + h) - ll(t)) / h else (ll(t + h) - ll(t - h)) / (2 * h) }
  s_zero <- (ll(1e-9) - ll(0)) / 1e-9
  if (t0 < 1e-6 && s_zero <= 0)
    return(list(tau2 = 0, tau2_default = t0, logLik_default = ll0, method = "boundary (score at 0 <= 0)",
                evaluations = evals, score_at_root = s_zero, bracket = I(c(0, 0))))
  lo <- max(0, t0 * (1 - 1e-3)); hi <- max(t0 * (1 + 1e-3), 1e-6)
  for (i in 1:30) {
    slo <- if (lo == 0) s_zero else score(lo)
    shi <- score(hi)
    if (slo > 0 && shi < 0) break
    if (slo <= 0) lo <- lo / 10
    if (shi >= 0) hi <- hi * 10
    if (lo < 1e-12) { lo <- 0 }
  }
  stopifnot(slo > 0, shi < 0)
  root <- stats::uniroot(score, lower = lo, upper = hi, f.lower = slo, f.upper = shi,
                         tol = 1e-15 * max(1, t0), maxiter = 200)
  list(tau2 = root$root, tau2_default = t0, logLik_default = ll0, method = "uniroot on central-difference score",
       evaluations = evals, score_at_root = root$f.root, bracket = I(c(lo, hi)))
}

fit_record_raw <- function(input, method, ref, tau2 = NULL, pairwise_input = NULL, shift = 0) {
  stopifnot(method %in% c("REML", "ML", "FE"), ref %in% input$treatments,
            identical(Sys.getlocale("LC_COLLATE"), "C"))
  d <- validate_input(input)
  arm <- !is.null(pairwise_input)
  if (!is.null(tau2))
    stopifnot(method %in% c("REML", "ML"), is.numeric(tau2),
              length(tau2) == 1L, is.finite(tau2), tau2 >= 0)
  warnings <- character()
  capture_warning <- function(w) {
    warnings <<- c(warnings, conditionMessage(w))
    invokeRestart("muffleWarning")
  }
  refusal <- function(error, stage) {
    # PREREG amendment A3: optimizer non-convergence is an oracle failure, not a refusal.
    cls <- if (stage == "netmetareg" && grepl("did not achieve convergence", conditionMessage(error), fixed = TRUE))
      "NONCONV" else "REFUSE"
    list(id = input$id, method = method, ref = ref, class = cls,
         stage = stage, message = conditionMessage(error),
         warnings = I(unique(warnings)))
  }

  # Catch only oracle errors. Failed validation/extraction invariants abort
  # the run; they must not masquerade as genuine oracle refusals.
  net <- tryCatch(withCallingHandlers({
    if (arm) {
      stopifnot(inherits(pairwise_input, "pairwise"))
      netmeta::netmeta(pairwise_input, reference.group = ref,
                      common = (method == "FE"), random = (method != "FE"))
    } else {
      netmeta::netmeta(TE, seTE, treat1, treat2, studlab, data = d,
                      sm = input$sm, reference.group = ref,
                      common = (method == "FE"), random = (method != "FE"))
    }
  }, warning = capture_warning), error = function(e) e)
  if (inherits(net, "error")) return(refusal(net, "netmeta"))

  stopifnot(is.data.frame(net$data), "covariate" %in% names(net$data))
  expected_covar <- d$covariate[match(as.character(net$data$.studlab), d$studlab)]
  stopifnot(identical(as.double(net$data$covariate), as.double(expected_covar)))
  if (arm) {
    stopifnot(all(c(".n1", ".n2", ".event1", ".event2") %in% names(net$data)))
  } else {
    stopifnot(is.null(net$data$.n1), is.null(net$data$.n2),
              is.null(net$data$.event1), is.null(net$data$.event2))
  }

  res <- tryCatch(withCallingHandlers({
    if (is.null(tau2)) {
      netmeta::netmetareg(net, covar = covariate, method.tau = method,
                         reference.group = ref)
    } else {
      netmeta::netmetareg(net, covar = covariate, method.tau = method,
                         reference.group = ref, tau2 = tau2)
    }
  }, warning = capture_warning), error = function(e) e)
  if (inherits(res, "error")) {
    rec <- refusal(res, "netmetareg")
    # A3 (revised): after a non-convergence, a refit at a fixed tau2 (no optimiser) tells whether the model
    # is identifiable (probe FIT -> the app must fit) or not (probe REDUCED/REFUSE -> the app must refuse).
    if (identical(rec$class, "NONCONV") && is.null(tau2))
      rec$probe_class <- fit_record_raw(input, method, ref, tau2 = 0.01, shift = shift)$class
    return(rec)
  }
  if (!is.null(tau2)) {
    # Exact equality is intentional: this is a fixed variance, not an estimate.
    stopifnot(length(res$tau2) == 1L, res$tau2 == tau2, isTRUE(res$vc.fix$tau2))
  }
  # PREREG amendment A6 (revised): polish netmetareg's REML/ML tau2 to the root of R's own likelihood score.
  polish <- NULL
  if (is.null(tau2) && method != "FE" && !arm && isTRUE(getOption("p28.polish_tau2", TRUE)) &&
      identical(extract_record(res, input, method, ref, arm, shift = shift)$class, "FIT")) {
    polish <- polish_tau2(res, method)
    res <- tryCatch(withCallingHandlers(
      netmeta::netmetareg(net, covar = covariate, method.tau = method, reference.group = ref, tau2 = polish$tau2),
      warning = capture_warning), error = function(e) stop("polished refit failed: ", conditionMessage(e)))
    stopifnot(res$tau2 == polish$tau2, isTRUE(res$vc.fix$tau2))
  }
  record <- extract_record(res, input, method, ref, arm, shift = shift)
  if (!is.null(polish)) {
    record$logLik <- as.numeric(stats::logLik(res))
    record$tau2_default <- polish$tau2_default
    record$logLik_default <- polish$logLik_default
    record$polish <- polish[c("method", "evaluations", "score_at_root", "bracket")]
    stopifnot(record$logLik >= polish$logLik_default - 1e-10)
  }
  record$warnings <- I(unique(warnings))
  if (!is.null(tau2)) {
    record$fixed_tau2 <- tau2
    record$logLik <- as.numeric(stats::logLik(res))
  }
  record
}

reference_records <- function(inputs, arm = FALSE) {
  records <- list()
  fitted_inputs <- 0L
  for (input in inputs) {
    pw <- NULL
    if (arm) {
      if (!input$id %in% c("baker2009", "hasselblad1998",
                           paste0("linde2015.", c("resp", "remi", "loss", "loss.ae", "ae")),
                           "linde2016.metadat", "smokingcessation.rob")) next
      prepared <- prepare_input(input$id)
      pw <- prepared$pairwise
      stopifnot(!is.null(pw))
      original <- validate_input(input)
      rebuilt <- validate_input(prepared$input)
      stopifnot(isTRUE(all.equal(original, rebuilt, tolerance = 0,
                                check.attributes = FALSE)))
    }
    fitted_inputs <- fitted_inputs + 1L
    # Informative arm-level fits (not gated): REML at the first treatment only (runtime).
    for (method in if (arm) "REML" else c("REML", "ML", "FE")) {
      for (ref in if (arm) input$treatments[1] else input$treatments) {
        key <- paste(input$id, method, ref, sep = "|")
        stopifnot(is.null(records[[key]]))
        records[[key]] <- fit_record(input, method, ref, pairwise_input = pw)
      }
    }
  }
  records <- records[sort(names(records))]
  list(records = records, inputs = fitted_inputs)
}

run_reference <- function(corpus = "data/corpus.json", only = NULL,
                          out_dir = "results") {
  check_versions()
  inputs <- read_corpus(corpus)
  ids <- vapply(inputs, `[[`, "", "id")
  selected <- select_ids(ids, only)
  inputs <- inputs[ids %in% selected]
  stopifnot(length(inputs) > 0L)
  started <- proc.time()[["elapsed"]]
  primary <- reference_records(inputs)
  cat("FIT/REFUSE/REDUCED/NONCONV:", table(factor(vapply(primary$records, `[[`, "", "class"),
      levels = c("FIT", "REFUSE", "REDUCED", "NONCONV"))), "\n")
  stopifnot(length(primary$records) ==
              sum(vapply(inputs, function(x) 3L * length(x$treatments), 0L)))
  write_json_exact(list(records = primary$records, informative_only = FALSE),
                   file.path(out_dir, "reference.json"))
  print_summary("reference", primary$inputs, primary$records, started)
  started <- proc.time()[["elapsed"]]
  informative <- reference_records(inputs, arm = TRUE)
  write_json_exact(list(records = informative$records, informative_only = TRUE),
                   file.path(out_dir, "reference-arm.json"))
  print_summary("reference-arm", informative$inputs, informative$records, started)
  invisible(primary$records)
}

if (sys.nframe() == 0L) {
  opt <- parse_options(commandArgs(trailingOnly = TRUE),
                       list(corpus = "data/corpus.json", only = NULL,
                            `out-dir` = "results"))
  run_reference(opt$corpus, opt$only, opt[["out-dir"]])
}
