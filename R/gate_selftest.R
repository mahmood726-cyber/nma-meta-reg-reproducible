# Synthetic tests for the comparison gate; no netmeta fitting required.
# Rscript --no-environ R/gate_selftest.R
source('R/compare.R')
interval <- list(est = 2, se = 0.25, lo = 1.5, hi = 2.5)
app_interval <- list(est = 2, se = 0.25, ci_lo = 1.5, ci_hi = 2.5)
rfit <- function(method) list(
  id = 'synthetic', method = method, ref = 'A', class = 'FIT',
  treatments = list('A', 'B'),
  perTreatment = list(B = list(d0 = interval, gamma = interval, dbar = interval)),
  tau2 = 0, k = 10, QE = 3, QEdf = 6, logLik = -5)
afit <- list(class = 'FIT',
  perTreatment = list(B = list(d0 = app_interval, gamma = app_interval,
                              dbar = app_interval)),
  fit = list(treatments = list('A', 'B')), tau2 = 0, n = 10, QE = 3, QEdf = 6)
ref <- list()
app <- list()
cond <- list()
for (method in c('FE', 'REML', 'ML')) {
  key <- paste('synthetic', method, 'A', sep = '|')
  ref[[key]] <- rfit(method)
  app[[key]] <- afit
  if (method != 'FE') cond[[key]] <- ref[[key]]
}
ref[['refusal|FE|A']] <- list(class = 'REFUSE')
ref[['reduced|FE|A']] <- list(class = 'REDUCED')
app[['refusal|FE|A']] <- app[['reduced|FE|A']] <- list(class = 'REFUSE')
baseline <- compare(list(records = app), list(records = ref), list(records = cond))
# FE = 12 coefficients + class + treatment set + k/QE/QEdf = 17;
# REML/ML each add tau2, 12 conditional coefficients, and optimality = 31.
stopifnot(nrow(baseline) == 81L, all(baseline$pass), !anyNA(baseline$pass),
          all(baseline$kind %in% c('coverage', 'class', 'exact', 'numeric',
                                 'tau2', 'conditional', 'optimality')))
expect_failure <- function(a = app, r = ref, cfit = cond, quantity, kind = NULL) {
  checks <- compare(a, r, cfit)
  bad <- !checks$pass & checks$quantity == quantity
  if (!is.null(kind)) bad <- bad & checks$kind == kind
  stopifnot(any(bad), !anyNA(checks$pass))
  invisible(checks)
}
fe <- 'synthetic|FE|A'
reml <- 'synthetic|REML|A'
changed <- app
changed[[fe]]$perTreatment$B$d0$est <- 2 * (1 + 1e-8)
expect_failure(changed, quantity = 'd0.est', kind = 'numeric')
changed <- app
changed[[reml]]$perTreatment$B$d0$est <- 2 * (1 + 1e-8)
checks <- expect_failure(changed, quantity = 'cond.d0.est', kind = 'conditional')
stopifnot(all(checks$pass[checks$key == reml & checks$quantity == 'd0.est']))
changed <- app
changed[[fe]] <- NULL
expect_failure(changed, quantity = 'coverage')
changed <- app
changed[['extra|FE|A']] <- afit
expect_failure(changed, quantity = 'coverage')
changed <- app
changed[['refusal|FE|A']] <- afit
expect_failure(changed, quantity = 'class')
changed <- app
changed[[fe]]$perTreatment$B <- NULL
expect_failure(changed, quantity = 'treatments')
changed <- app
changed[[fe]]$QE <- changed[[fe]]$QEdf <- NULL
checks <- expect_failure(changed, quantity = 'QE')
stopifnot(any(!checks$pass & checks$quantity == 'QEdf'),
          is.na(checks$app[checks$key == fe & checks$quantity == 'QE']))
changed <- app
changed[[fe]]$n <- 10 + 1e-10
expect_failure(changed, quantity = 'k', kind = 'exact')
changed <- app
changed[[reml]]$QE <- 3 + 1e-7
expect_failure(changed, quantity = 'QE')
changed <- app
changed[[reml]]$tau2 <- 2e-6
expect_failure(changed, quantity = 'tau2')
expect_failure(cfit = NULL, quantity = 'cond.d0.est')
bad_cond <- cond
bad_cond[[reml]]$logLik <- -5 - 2e-9
expect_failure(cfit = bad_cond, quantity = 'optimality')
better_cond <- cond
better_cond[[reml]]$logLik <- -4
stopifnot(all(compare(app, ref, better_cond)$pass))
changed <- app
changed[[fe]]$perTreatment$B$d0$est <- Inf
expect_failure(changed, quantity = 'd0.est')
cat('GATE SELFTEST: PASS\n')
