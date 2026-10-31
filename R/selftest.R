# One small input only. This deliberately never invokes the full corpus.
# Rscript --no-environ R/selftest.R
source("R/conditional.R")
started <- proc.time()[["elapsed"]]
build_corpus(only = "example.builtin", out_dir = "data/smoke")
inputs <- read_corpus("data/smoke/corpus.json")
stopifnot(length(inputs) == 1L, inputs[[1]]$id == "example.builtin")
input <- inputs[[1]]
d <- input$rows
stopifnot(nrow(d) == 10L, d$studlab[1] == "S01", d$treat1[1] == "B",
          d$treat2[1] == "A", d$TE[1] == -0.30, d$seTE[1] == 0.10,
          identical(input$treatments, c("A", "B", "C")))
records <- run_reference("data/smoke/corpus.json", only = "example.builtin",
                         out_dir = "results/smoke")
stopifnot(length(records) == 9L,
          all(vapply(records, function(x) x$class == "FIT", logical(1))))
near <- function(x, y) {
  stopifnot(length(x) == length(y), all(is.finite(c(x, y))),
            all(abs(x - y) / pmax(1, abs(y)) <= 1e-9))
}
conditional_count <- 0L
for (ref in input$treatments) {
  # Independent closed-form GLS check of the FE fit, including sign mapping
  # and the covariance term in predictions at xbar.
  trts <- setdiff(input$treatments, ref)
  X0 <- vapply(trts, function(t) as.numeric(d$treat1 == t) -
                 as.numeric(d$treat2 == t), numeric(nrow(d)))
  X <- cbind(X0, X0 * d$covariate)
  w <- 1 / d$seTE^2
  V <- solve(crossprod(X, X * w))
  b <- as.numeric(V %*% crossprod(X, d$TE * w))
  record <- records[[paste(input$id, "FE", ref, sep = "|")]]
  stopifnot(record$k == 10L, record$QEdf == 6L, record$tau2 == 0,
            length(record$used_rows) == 10L)
  near(record$xbar, mean(d$covariate))
  near(record$QE, sum(w * (d$TE - as.numeric(X %*% b))^2))
  for (i in seq_along(trts)) {
    j <- length(trts) + i
    got <- record$perTreatment[[trts[i]]]
    near(c(got$d0$est, got$gamma$est), b[c(i, j)])
    near(c(got$d0$se, got$gamma$se), sqrt(diag(V))[c(i, j)])
    cvec <- numeric(length(b))
    cvec[i] <- 1
    cvec[j] <- record$xbar
    near(got$dbar$est, sum(cvec * b))
    near(got$dbar$se, sqrt(as.numeric(crossprod(cvec, V %*% cvec))))
  }
  for (method in c("REML", "ML")) {
    optimum <- records[[paste(input$id, method, ref, sep = "|")]]
    fixed <- conditional_fit(input, method, ref, optimum$tau2)
    stopifnot(fixed$class == "FIT", fixed$tau2 == optimum$tau2)
    near(numeric_leaves(fixed$perTreatment), numeric_leaves(optimum$perTreatment))
    near(fixed$logLik, optimum$logLik)
    # A strictly positive, exactly representable value also tests fixation
    # when the unconstrained optimizer is on the zero boundary.
    positive <- conditional_fit(input, method, ref, 0.03125)
    stopifnot(positive$class == "FIT", positive$tau2 == 0.03125,
              positive$fixed_tau2 == 0.03125, is.finite(positive$logLik))
    conditional_count <- conditional_count + 2L
  }
}
cat(sprintf("selftest input=example.builtin configurations=9 conditional_refits=%d GLS_checks=PASS runtime=%.3fs\n",
            conditional_count, proc.time()[["elapsed"]] - started))
