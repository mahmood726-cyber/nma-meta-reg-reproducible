Task 4 implementation and reviewer run notes

The gate leaves PREREG.md unchanged. R/compare.R accepts wrapped JSON objects
or named record maps. Missing numeric values fail, including original-page QE
and QEdf. Absent conditional records fail their coefficient and optimality
checks. Exact coverage reports one failed row per missing or extra key.

Run from the archive root. All JSON reads use simplifyVector = FALSE.

Prerequisites:
- The full data/corpus.json and results/reference.json from task 1.
- results/app-original.json and results/app-fixed.json from the page harness.
- The versions pinned in PREREG.md; digest is needed for SHA-256.
- The reviewer-owned expected/paper_values.json after the first complete run.

Commands:
    Rscript --no-environ R/gate_selftest.R
    Rscript --no-environ R/run_conditional.R --app results/app-original.json
    Rscript --no-environ R/run_conditional.R --app results/app-fixed.json
    Rscript --no-environ tools/make_inventory.R
    Rscript --no-environ validate.R

The standalone conditional commands archive results/conditional-original.json
and results/conditional-fixed.json. Validation independently rebuilds conditional
records under .validate-work/ and uses those fresh values for its comparisons.

SOURCE_SHA256.json has a files object mapping relative slash-separated paths to
lowercase SHA-256 strings. The R generator inventories hidden files as well as
ordinary files, excluding only root .git/, .validate-work/, and the manifest
itself. Regenerate the inventory after any archive change, including tables,
expected counts, figures, or logs. Do not redirect validation output to a new
file inside the archive unless it is under .validate-work/.

The expected-count JSON has two top-level objects named original and fixed.
Each has integer fields passed and checks, corresponding to P and N in the
printed P/N counts. No expected values are supplied or inferred by this code.
If the file is absent, validation prints both counts and a warning, then exits
with status 1. The reviewer must enter the observed counts, regenerate the
inventory, and remove the previous .validate-work/ before a new validation.
An existing .validate-work/ is always refused and is never automatically erased.

Original-page failures are reported and must match the reviewer counts.
Every fixed-page check must pass. A successful final line is N/N checks pass.
The four planted defects are required to fail the comparison, after confirming
that the unmodified fixed baseline passes. D1b must fail a conditional check.
The plant runner also explicitly refits REML and ML with sigma2 = 0 and checks
that both the returned variance and fixed variance are exactly zero.

R/plant.R can be run separately; it makes a fresh reference and fresh companions
from the archived fixed app, writing .validate-work/plant-reference.json.
Its exit status is nonzero for any escaped defect or failed baseline.

Validation writes .validate-work/corpus.json and its row/dataset ledgers,
reference.json, conditional-original.json, conditional-fixed.json,
checks-original.csv, checks-fixed.csv, summary-original.csv, summary-fixed.csv,
and results/table1.csv plus results/table2.csv. R/tables.R can also regenerate
the two tables from the saved checks. Table 2 class counts come from R.

CSV notes: app and r are text columns to accommodate exact class/treatment
checks and 17-digit numeric representations; missing values are NA.
Per-quantity tolerance cells list all applicable tolerances separated by a
semicolon, preserving FE versus REML/ML distinctions. TOTAL sums check/pass
counts; difference columns contain maxima. Optimality differences are signed
log-likelihood losses, as specified, and are excluded from the printed largest
normalised numeric difference.

Verification limits and doubts:
- Node and Rscript were not executed. R syntax, synthetic tests, refits,
  zero-boundary behavior, gate counts, and planted-defect rejection require
  reviewer execution.
- At implementation time only smoke corpus/reference files existed. The full
  corpus, both full app outputs, full reference, and expected counts were absent.
  No numerical results, tables, or reviewer counts were fabricated.
- Static readback and delimiter checks do not establish R runtime correctness.
- SOURCE_SHA256.json describes the files present when generated; regenerate
  after other task outputs have been completed.
