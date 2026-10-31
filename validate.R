# Run from the archive root: Rscript --no-environ validate.R
validate <- function() {
  source('R/versions.R')
  check_versions()
  stopifnot(identical(Sys.setlocale('LC_COLLATE', 'C'), 'C'))
  source('tools/make_inventory.R')
  check_inventory()
  if (file.exists('.validate-work')) stop('Refusing existing .validate-work/.')
  if (!dir.create('.validate-work')) stop('Cannot create .validate-work/.')
  source('R/run_conditional.R')
  source('R/gate_io.R')
  source('R/tables.R')
  source('R/plant.R')

  cat('Rebuilding corpus\n')
  build_corpus(out_dir = '.validate-work')
  fresh_corpus <- read_gate_json('.validate-work/corpus.json')
  archived_corpus <- read_gate_json('data/corpus.json')
  if (!identical(fresh_corpus, archived_corpus))
    stop('Fresh corpus differs from data/corpus.json.')
  inputs <- read_corpus('.validate-work/corpus.json')
  ref <- fresh_reference(inputs, '.validate-work/reference.json')
  assert_reference_equal(read_gate_json('.validate-work/reference.json'),
                         read_gate_json('results/reference.json'))

  all_checks <- list()
  fixed_app <- fixed_cond <- NULL
  for (variant in c('original', 'fixed')) {
    app <- read_gate_json(paste0('results/app-', variant, '.json'))
    cond <- conditional_records(inputs, app, ref, paste(variant, 'conditional'))
    write_json_exact(list(records = cond, informative_only = FALSE),
      paste0('.validate-work/conditional-', variant, '.json'))
    checks <- compare(app, ref, cond)
    if (!nrow(checks)) stop('Empty comparison gate: ', variant)
    all_checks[[variant]] <- checks
    write_gate_csv(checks, paste0('.validate-work/checks-', variant, '.csv'))
    write_gate_csv(summarise_checks(checks),
                   paste0('.validate-work/summary-', variant, '.csv'))
    print_gate_counts(variant, checks)
    if (variant == 'fixed') {
      fixed_app <- app
      fixed_cond <- cond
    }
  }
  # Fresh tables go to .validate-work (archived results/ must stay byte-identical);
  # then they must equal the archived tables.
  write_tables(all_checks$original, all_checks$fixed, inputs, ref, out_dir = '.validate-work')
  for (tb in c('table1.csv', 'table2.csv'))
    if (file.exists(file.path('results', tb)) &&
        !identical(readLines(file.path('results', tb)), readLines(file.path('.validate-work', tb))))
      stop('Fresh ', tb, ' differs from results/', tb)

  # Reviewer-owned file; never infer or write its values from this run.
  # Schema: { 'original': { 'passed': P, 'checks': N },
  #           'fixed':    { 'passed': P, 'checks': N } }
  expected_path <- 'expected/paper_values.json'
  if (!file.exists(expected_path)) {
    warning('Missing expected/paper_values.json; reviewer must record the counts above.',
            immediate. = TRUE)
    return(1L)
  }
  expected <- read_gate_json(expected_path)
  for (variant in c('original', 'fixed')) {
    e <- expected[[variant]]
    passed <- scalar_number(e$passed)
    count <- scalar_number(e$checks)
    if (!is.finite(passed) || !is.finite(count) || passed < 0 || count <= 0 ||
        passed != floor(passed) || count != floor(count) || passed > count)
      stop('Malformed expected counts for ', variant)
    checks <- all_checks[[variant]]
    if (passed != sum(checks$pass) || count != nrow(checks))
      stop('Reviewer count mismatch for ', variant, ': observed ',
           sum(checks$pass), '/', nrow(checks))
  }
  # Original failures are the pre-fix result and are constrained by its counts.
  # The fixed variant must pass every check, in addition to matching its counts.
  fixed <- all_checks$fixed
  if (!all(fixed$pass)) stop('Fixed variant failed ', sum(!fixed$pass), ' checks.')
  run_plants(fixed_app, ref, fixed_cond, inputs)
  cat(sprintf('%d/%d checks pass\n', nrow(fixed), nrow(fixed)))
  0L
}

status <- tryCatch(validate(), error = function(e) {
  message('VALIDATION FAILED: ', conditionMessage(e))
  1L
})
quit(save = 'no', status = status)
