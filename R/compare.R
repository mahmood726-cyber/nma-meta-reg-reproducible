# Keyed checks; inputs may be records maps or their JSON wrappers.
record_map <- function(x) {
  if (is.list(x) && 'records' %in% names(x)) x <- x[['records']]
  if (is.null(x)) return(list())
  if (!is.list(x) || (length(x) && (is.null(names(x)) ||
      anyNA(names(x)) || any(!nzchar(names(x))) || anyDuplicated(names(x)))))
    stop('Expected a uniquely named configuration map.')
  x
}

scalar_number <- function(x) {
  if (is.numeric(x) && length(x) == 1L && is.finite(x)) as.double(x)
  else NA_real_
}

compare <- function(app, ref, cond = NULL) {
  app <- record_map(app)
  ref <- record_map(ref)
  cond <- record_map(cond)
  checks <- list()
  # Text columns preserve both exact labels and 17-digit numeric values.
  display <- function(x) {
    if (is.null(x) || !length(x)) return(NA_character_)
    if (length(x) == 1L && is.na(x)) return(NA_character_)
    if (is.numeric(x)) return(paste(sprintf('%.17g', x), collapse = ';'))
    paste(as.character(x), collapse = ';')
  }
  add <- function(key, quantity, treatment = '', a = NULL, r = NULL,
                  tol = 0, kind = 'exact', pass = NULL, diff = NULL) {
    if (is.null(diff)) {
      an <- scalar_number(a)
      rn <- scalar_number(r)
      diff <- if (is.na(an) || is.na(rn)) NA_real_ else abs(an - rn) / max(1, abs(rn))
    }
    if (is.null(pass)) pass <- is.finite(diff) && diff <= tol
    checks[[length(checks) + 1L]] <<- data.frame(
      key = key, quantity = quantity, treatment = treatment,
      app = display(a), r = display(r), diff = diff, tol = tol,
      pass = isTRUE(pass), kind = kind, stringsAsFactors = FALSE)
  }
  for (key in sort(setdiff(names(ref), names(app))))
    add(key, 'coverage', a = 'missing', r = 'present', kind = 'coverage', pass = FALSE)
  for (key in sort(setdiff(names(app), names(ref))))
    add(key, 'coverage', a = 'extra', r = 'absent', kind = 'coverage', pass = FALSE)
  for (key in sort(intersect(names(app), names(ref)))) {
    a <- app[[key]]
    r <- ref[[key]]
    # A3 (revised): a NONCONV configuration's expected class is that of R's fixed-tau2 probe refit.
    nonconv_fit <- identical(r$class, 'NONCONV') && identical(r$probe_class, 'FIT')
    class_ok <- identical(a$class, 'FIT') && (identical(r$class, 'FIT') || nonconv_fit) ||
      identical(a$class, 'REFUSE') && (r$class %in% c('REFUSE', 'REDUCED') ||
                                       identical(r$class, 'NONCONV') && !nonconv_fit)
    add(key, 'class', a = a$class, r = r$class, kind = 'class', pass = class_ok)
    # PREREG amendment A3: R's optimizer failed; the app's fit is checked against netmetareg
    # refitted at the app's tau2 (conditional, 1e-9) plus k/QE/QEdf from that refit.
    if (identical(a$class, 'FIT') && nonconv_fit) {
      cfit <- cond[[key]]
      if (!identical(cfit$class, 'FIT')) cfit <- NULL
      trts <- setdiff(unlist(r$treatments, use.names = FALSE), r$ref)
      for (treatment in sort(trts)) for (q in c('d0', 'gamma', 'dbar')) for (field in c('est', 'se', 'lo', 'hi')) {
        app_field <- switch(field, lo = 'ci_lo', hi = 'ci_hi', field)
        add(key, paste0('cond.', q, '.', field), treatment,
            scalar_number(a$perTreatment[[treatment]][[q]][[app_field]]),
            scalar_number(cfit$perTreatment[[treatment]][[q]][[field]]), 1e-9, 'conditional')
      }
      add(key, 'k', a = scalar_number(a$n), r = scalar_number(cfit$k), tol = 0, kind = 'exact')
      add(key, 'QE', a = scalar_number(a$QE), r = scalar_number(cfit$QE), tol = 1e-9, kind = 'numeric')
      add(key, 'QEdf', a = scalar_number(a$QEdf), r = scalar_number(cfit$QEdf), tol = 0, kind = 'exact')
      next
    }
    if (!identical(a$class, 'FIT') || !identical(r$class, 'FIT')) next
    method <- r$method
    if (length(method) != 1L || !method %in% c('FE', 'REML', 'ML'))
      stop('Invalid reference method: ', key)
    trts <- setdiff(unlist(r$treatments, use.names = FALSE), r$ref)
    at <- names(a$perTreatment)
    rt <- names(r$perTreatment)
    treatment_ok <- !anyDuplicated(at) && !anyDuplicated(rt) &&
      setequal(at, trts) && setequal(rt, trts)
    # The harness also retains the full treatment set in fit$treatments.
    if (!is.null(a$fit$treatments))
      treatment_ok <- treatment_ok &&
        setequal(unlist(a$fit$treatments, use.names = FALSE),
                 unlist(r$treatments, use.names = FALSE))
    add(key, 'treatments', a = sort(at), r = sort(trts), pass = treatment_ok)
    numeric_tol <- if (method == 'FE') 1e-9 else 1e-6
    quantities <- function(target, prefix, tol, kind) {
      for (treatment in sort(trts)) for (q in c('d0', 'gamma', 'dbar')) {
        for (field in c('est', 'se', 'lo', 'hi')) {
          app_field <- switch(field, lo = 'ci_lo', hi = 'ci_hi', field)
          av <- scalar_number(a$perTreatment[[treatment]][[q]][[app_field]])
          rv <- scalar_number(target$perTreatment[[treatment]][[q]][[field]])
          add(key, paste0(prefix, q, '.', field), treatment, av, rv, tol, kind)
        }
      }
    }
    quantities(r, '', numeric_tol, 'numeric')
    if (method != 'FE')
      add(key, 'tau2', a = scalar_number(a$tau2), r = scalar_number(r$tau2),
          tol = 1e-6, kind = 'tau2')
    for (q in c('k', 'QE', 'QEdf')) {
      av <- scalar_number(a[[if (q == 'k') 'n' else q]])
      rv <- scalar_number(r[[q]])
      add(key, q, a = av, r = rv, tol = if (q == 'QE') 1e-9 else 0,
          kind = if (q == 'QE') 'numeric' else 'exact')
    }
    if (method != 'FE') {
      cfit <- cond[[key]]
      # An absent/refused/reduced companion fails all its numeric checks.
      if (!identical(cfit$class, 'FIT')) cfit <- NULL
      quantities(cfit, 'cond.', 1e-9, 'conditional')
      cll <- scalar_number(cfit$logLik)
      rll <- scalar_number(r$logLik)
      add(key, 'optimality', a = cll, r = rll, tol = 1e-9,
          kind = 'optimality', diff = rll - cll,
          pass = is.finite(cll) && is.finite(rll) && cll >= rll - 1e-9)
    }
  }
  if (!length(checks)) return(data.frame(key = character(), quantity = character(),
    treatment = character(), app = character(), r = character(), diff = double(),
    tol = double(), pass = logical(), kind = character()))
  out <- do.call(rbind, checks)
  rownames(out) <- NULL
  out
}
