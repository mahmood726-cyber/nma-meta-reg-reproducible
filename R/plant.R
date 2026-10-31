# Rscript --no-environ R/plant.R
# Standalone: fresh reference and conditional fits, no archived oracle reuse.
source('R/run_conditional.R')
source('R/gate_io.R')

run_plants <- function(app, ref, cond, inputs = NULL) {
  app <- record_map(app)
  ref <- record_map(ref)
  baseline <- compare(app, ref, cond)
  if (!nrow(baseline) || !all(baseline$pass))
    stop('Planted-defect baseline must pass before mutation.')
  select_fit <- function(method) {
    keys <- sort(names(ref))
    keys <- keys[vapply(keys, function(key)
      identical(ref[[key]]$class, 'FIT') &&
      identical(ref[[key]]$method, method) &&
      identical(app[[key]]$class, 'FIT'), logical(1))]
    if (!length(keys)) stop('No FIT configuration for plant: ', method)
    keys[1]
  }
  fe <- select_fit('FE')
  reml <- select_fit('REML')
  # Explicit integration check for sigma2 = 0, including boundary logLik.
  if (!is.null(inputs)) {
    ids <- vapply(inputs, function(x) x$id, '')
    for (method in c('REML', 'ML')) {
      key <- select_fit(method)
      r <- ref[[key]]
      input <- inputs[[match(r$id, ids)]]
      cat(sprintf('zero-variance check input=%s method=%s\n', input$id, method))
      flush.console()
      zero <- fit_record(input, method, r$ref, tau2 = 0)
      stopifnot(zero$class == 'FIT', zero$tau2 == 0, zero$fixed_tau2 == 0,
                is.finite(zero$logLik))
    }
  }
  rejected <- logical(4)
  test <- function(label, mutated, kind, index) {
    checks <- compare(mutated, ref, cond)
    failures <- sum(!checks$pass)
    rejected[index] <<- failures > 0L && any(!checks$pass & checks$kind == kind)
    cat(sprintf('%s: %d failing checks (%s)\n', label, failures,
                if (rejected[index]) 'rejected' else 'NOT REJECTED'))
  }
  perturb <- function(key) {
    mutated <- app
    treatment <- sort(names(mutated[[key]]$perTreatment))[1]
    value <- scalar_number(mutated[[key]]$perTreatment[[treatment]]$d0$est)
    if (!is.finite(value) || value == 0)
      stop('Required first-treatment d0.est cannot support a relative plant: ', key)
    mutated[[key]]$perTreatment[[treatment]]$d0$est <- value * (1 + 1e-8)
    mutated
  }
  test('D1 FE d0.est * (1 + 1e-8)', perturb(fe), 'numeric', 1)
  # tau2 is unchanged: reusing the fresh companion is exactly the same refit.
  test('D1b REML d0.est * (1 + 1e-8)', perturb(reml), 'conditional', 2)
  deleted <- app
  deleted[[sort(names(app))[1]]] <- NULL
  test('D2 configuration deleted', deleted, 'coverage', 3)
  refusals <- sort(names(app)[vapply(app, function(x)
    identical(x$class, 'REFUSE'), logical(1))])
  if (!length(refusals)) stop('No REFUSE configuration available for D3.')
  flipped <- app
  flipped[[refusals[1]]] <- app[[fe]]
  flipped[[refusals[1]]]$class <- 'FIT'
  test('D3 REFUSE changed to FIT with copied numbers', flipped, 'class', 4)
  cat(sprintf('PLANTED DEFECTS: %d/4 rejected\n', sum(rejected)))
  if (!all(rejected)) stop('A planted defect escaped its required gate check.')
  invisible(TRUE)
}

if (sys.nframe() == 0L) {
  status <- tryCatch({
    check_versions()
    inputs <- read_corpus('data/corpus.json')
    app <- read_gate_json('results/app-fixed.json')
    ref <- fresh_reference(inputs, '.validate-work/plant-reference.json')
    cond <- conditional_records(inputs, app, ref, 'plant conditional')
    run_plants(app, ref, cond, inputs)
    0L
  }, error = function(e) {
    message('PLANTED DEFECTS FAILED: ', conditionMessage(e))
    1L
  })
  quit(save = 'no', status = status)
}
