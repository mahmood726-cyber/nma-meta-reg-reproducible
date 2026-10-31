# Codex task 4 — comparison gate, validate.R, planted defects (paper 28)

Work only inside this folder. PREREG.md is binding (do not edit). Inputs (already written by tasks 1–2; read their code):
data/corpus.json, results/reference.json (R/reference.R), R/conditional.R, harness output files
results/app-original.json and results/app-fixed.json (harness/run_page.cjs). Neither Rscript nor node runs in your sandbox:
write the code carefully; the reviewer runs it.

Formats (verified by the reviewer): R records (R/reference.R `extract_record`) use perTreatment[[k]]$d0/gamma/dbar with
fields est, se, lo, hi; the harness records (harness/run_page.cjs `runConfiguration`) use perTreatment[k].d0/dbar/gamma with
est, se, ci_lo, ci_hi, plus tau2, n, Q, QE, QEdf (QE/QEdf absent on the original page), class FIT/REFUSE.
Reference file: {records: {key: record}, informative_only}. Harness file: {records: {key: record}, scripts, ...}.
JSON numbers are written with 17 significant digits (R/io.R write_json_exact); read with jsonlite::fromJSON(simplifyVector = FALSE).
The full-corpus R run takes ~3 s per netmetareg fit; validate.R must print progress per input.

## R/compare.R — function `compare(app, ref, cond = NULL)` returning a data.frame of keyed checks
Columns: key (input|method|ref), quantity, treatment ("" for global), app, r, diff (normalised |app-r|/max(1,|r|)), tol, pass, kind.
Per PREREG:
- Coverage: the set of configuration keys must be identical (missing/extra key -> one failing "coverage" check each).
- Outcome class: app FIT vs R FIT; app REFUSE vs R REFUSE or REDUCED -> pass; otherwise fail (quantity "class").
- For R FIT & app FIT: treatment set equal (exact); per non-reference treatment: d0.est/se/lo/hi, gamma.est/se/lo/hi,
  dbar.est/se/lo/hi; global: tau2 (REML/ML only), k (exact; app n), QE (1e-9), QEdf (exact).
  If the app has no QE field (original page) -> QE/QEdf checks FAIL (value NA), they are not skipped.
  Tolerance: FE -> 1e-9 everything; REML/ML -> 1e-6 for tau2 and all tau2-dependent quantities.
- Conditional companion (REML/ML FIT with app FIT): `cond` = list keyed like reference with the netmetareg refit at sigma2 =
  app tau2 (R/conditional.R); checks cond.<quantity> for d0/gamma/dbar (12 per treatment) at 1e-9, and
  "optimality": cond$logLik >= ref$logLik - 1e-9 (pass/fail, diff = ref$logLik - cond$logLik).
- Each check has kind in {coverage, class, exact, numeric, tau2, conditional, optimality}.

## R/run_conditional.R
Given an app result file, refit every REML/ML FIT configuration (where the app also FIT) with sigma2 fixed at the app's tau2;
write results/conditional-<variant>.json. NOTE app tau2 may be exactly 0: rma.mv with sigma2 = 0 must still work (check).

## validate.R (archive root; one command `Rscript --no-environ validate.R`)
1. source R/versions.R; check_versions() (fail-closed; prints versions); LC_COLLATE C.
2. SHA-256 inventory: every file in the archive except .git/, .validate-work/, SOURCE_SHA256.json must be listed in
   SOURCE_SHA256.json with matching hash (and vice versa). Write also tools/make_inventory.R that regenerates SOURCE_SHA256.json.
3. Refuse if .validate-work/ exists; create it. Rebuild the corpus fresh (R/build_corpus.R writing into .validate-work) and require
   it identical to data/corpus.json (parsed values identical).
4. Refit the reference fresh (R/reference.R -> .validate-work/reference.json); require all numbers within 1e-12 of
   results/reference.json and identical classes.
5. For variant in original, fixed: conditional refits fresh from the archived app file; compare(app, fresh ref, fresh cond);
   write .validate-work/checks-<variant>.csv and a per-quantity summary .validate-work/summary-<variant>.csv (quantity,
   checks, passed, max_diff, tolerance) and print `<variant>: P/N checks pass` and the largest normalised difference.
6. Expected counts in expected/paper_values.json (written by the reviewer after the first full run): the printed counts must
   equal them (both variants), else stop. If the file is absent, print a warning and the counts, and exit nonzero.
7. Final line for the fixed variant: `N/N checks pass` (only if all pass), exit status 0; any failure -> quit(status = 1).

## R/plant.R — planted-defect self test (must FAIL the gate each time)
Using the archived fixed app file and fresh reference: (D1) multiply one numeric app value (first FE FIT config, first treatment,
d0.est) by (1 + 1e-8) -> at least one check fails; (D1b) same on a REML config's d0.est -> conditional check fails;
(D2) delete one configuration -> coverage fails; (D3) turn one REFUSE into a FIT with numbers copied from another config -> class fails.
Print each plant with the number of failing checks and `PLANTED DEFECTS: 4/4 rejected`; exit nonzero if any plant passes.

## R/tables.R
From the checks of both variants write results/table1.csv with columns quantity, checks_before, passed_before, checks_after,
passed_after, max_difference_before, max_difference_after, tolerance, and a TOTAL row (sums), plus results/table2.csv (inputs:
id, source, covariate, treatments, studies, supplied rows, used rows, configurations, FIT/REFUSE/REDUCED counts).
At the end list files written and doubts.
