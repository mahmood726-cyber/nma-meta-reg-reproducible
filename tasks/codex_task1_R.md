# Codex task 1 — R corpus builder and netmetareg reference (paper 28)

Work ONLY inside this folder (nma-meta-reg-reproducible). Read PREREG.md first: it is binding. Do not edit PREREG.md.
R: `Rscript --no-environ <file>` (R 4.6.0; netmeta 3.7-0, meta 8.5-0, metafor 5.2-1, metadat 1.6-0, jsonlite 2.0.0 are in the
system library; nothing may be installed; no network). Keep any test run small; the full run is done by the reviewer.
The netmetareg source is in ../work/netmetareg_src.txt (read it; it defines the keep rule, V, rma.mv call).

Write:

## R/versions.R
`check_versions()` — stop() unless R.version is 4.6.0 and packageVersion of netmeta, meta, metafor, metadat, jsonlite equal
3.7.0, 8.5.0, 5.2.1, 1.6.0, 2.0.0 exactly; print .libPaths() and the versions. Also `Sys.setlocale("LC_COLLATE", "C")` and
assert it took effect (sort(c("b","B","a","_","A")) must be c("A","B","_","a","b")).

## R/build_corpus.R  -> data/corpus.json, data/row-ledger.csv, data/dataset-ledger.csv
Build the 10 inputs of PREREG exactly (ids: baker2009, hasselblad1998, linde2015.resp, linde2015.remi, linde2015.loss,
linde2015.loss.ae, linde2015.ae, linde2016.netmeta, linde2016.metadat, smokingcessation.rob) plus the probe inputs
probe.constcov (baker2009 rows with covariate set to 2000 for every row) and probe.disconnected and example.builtin (see below).
- Arm-level inputs: `pairwise(..., sm = "OR")` with defaults; studlab = a unique study label (baker2009: paste(study, year)? NO —
  use `id` where the dataset has one, else the study column; record which). Linde2015: treat = list(treatment1..3), event =
  list(<outcome>1..3), n = list(n1..n3), studlab = id. Hasselblad: treat = trt, event = xi, n = ni, studlab = study.
  Linde2016 metadat: treat = int, event = resp, n = n, studlab = id. smokingcessation: as in the netmetareg help page, studlab =
  row number (pairwise default), covariate rob = rep(1:2, 12).
- Covariate per contrast row = the study's covariate value (assert it is constant within study; fail otherwise).
- linde2016.netmeta: rows of netmeta::Linde2016 as supplied: TE = lnOR, seTE = selnOR, treat1, treat2, studlab = id, covariate year.
- Treatment labels: keep as in the data. If any label contains a comma, stop (the app input is comma separated).
- example.builtin: the 10 rows in the default textarea of app/original/nma-meta-reg/index.html (format
  `studyId, trtA, trtB, yi, sei, covariate`); map to R as treat1 = trtB, treat2 = trtA, TE = yi (see PREREG sign mapping).
- probe.disconnected: example.builtin plus two studies S11, S12 comparing D vs E (yi -0.2/-0.1, sei 0.1/0.12, covariate 50/60).
corpus.json: array of inputs {id, source, sm, covariate_name, rows: [{studlab, treat1, treat2, TE, seTE, covariate}], treatments
(sorted, C order), supplied_rows, used_rows}. Write numbers with full precision (jsonlite digits = NA) so that JS reads the same doubles
(check by round trip in R: fromJSON(toJSON(x, digits=NA)) identical). row-ledger: input id, supplied rows, rows after pairwise, dropped and why.

## R/reference.R  -> results/reference.json (+ results/reference-arm.json, informative only)
For each input in data/corpus.json and each method in REML, ML, FE and each reference in input$treatments:
`net <- netmeta(TE, seTE, treat1, treat2, studlab, data = d, reference.group = ref, common = (method=="FE"), random = (method != "FE"))`
then `netmetareg(net, covar = covariate, method.tau = method, reference.group = ref)` — covariate must be found the way netmetareg
looks it up (column of net$data / data argument; check that it is the per-row value). Wrap in tryCatch:
- error in netmeta or netmetareg -> class "REFUSE", keep the message.
- fit whose coefficient names do not include all 2p expected (p = #treatments - 1: treatment k and `k:covariate`) -> "REDUCED".
- otherwise "FIT": record per non-reference treatment k (key by the ORIGINAL treatment label; map netmetareg's abbreviated/underscored
  column names back carefully and assert a bijection): d0 est/se/lo/hi (coef k), gamma est/se/lo/hi (coef `k:<covar.name>`),
  dbar est/se/lo/hi at xbar where xbar = mean(res$data[[covar.name]]) over the rows rma.mv used (assert k rows) — est = c'b,
  se = sqrt(c'Vc) with V = vcov(res), limits est -/+ qnorm(0.975)*se. Global: tau2 = res$sigma2 (REML/ML; 0 for FE),
  k = res$k, QE = res$QE, QEdf = res$k - res$p, xbar, logLik = as.numeric(logLik(res)), and the used rows
  (studlab, treat1, treat2 after netmetareg's keep/flip, so the reviewer can see which contrasts were kept).
- Store all numbers with digits = NA. Key: `<input>|<method>|<ref>`.
Also write R/conditional.R: a function `conditional_fit(input, method, ref, tau2)` refitting netmetareg with
`sigma2 = tau2` passed through `...` to rma.mv (check that rma.mv really fixes it: res$sigma2 == tau2 exactly) and returning the same
record plus logLik at that tau2 (same method: REML or ML). Used later with the app's tau2.
Also `reference-arm.json`: for the arm-level inputs, the same netmetareg fits on the arm-level pairwise object (so V includes the
multi-arm covariance), for an informative difference table only.
Print a one-line summary: inputs, configurations, FIT/REFUSE/REDUCED counts, runtime, and gc() max memory.

Test on one small input only (example.builtin, baker2009) and report the summary lines. Do not run the full corpus.
At the end, list every file you wrote and anything you were unsure about.
