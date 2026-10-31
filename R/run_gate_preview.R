# Reviewer run (not part of validate.R): conditional refits for both app variants and the comparison,
# writing results/conditional-<variant>.json and results/checks-<variant>.csv / summary-<variant>.csv.
source("R/run_conditional.R")
source("R/gate_io.R")
check_versions()
inputs <- read_corpus("data/corpus.json")
ref <- read_gate_json("results/reference.json")
for (variant in c("fixed", "original")) {
  app <- read_gate_json(paste0("results/app-", variant, ".json"))
  cond <- conditional_records(inputs, app, ref, paste(variant, "conditional"))
  write_json_exact(list(records = cond, informative_only = FALSE), paste0("results/conditional-", variant, ".json"))
  checks <- compare(app, ref, cond)
  write_gate_csv(checks, paste0("results/checks-", variant, ".csv"))
  write_gate_csv(summarise_checks(checks), paste0("results/summary-", variant, ".csv"))
  print_gate_counts(variant, checks)
  flush.console()
}
