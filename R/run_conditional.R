# Rscript --no-environ R/run_conditional.R --app results/app-fixed.json
# Optional: --reference FILE --corpus FILE --out FILE
source('R/conditional.R')
source('R/compare.R')

conditional_records <- function(inputs, app, ref, label = 'conditional') {
  app <- record_map(app)
  ref <- record_map(ref)
  records <- list()
  for (input in inputs) {
    cat(sprintf('%s input=%s\n', label, input$id))
    flush.console()
    for (method in c('REML', 'ML')) for (reference in input$treatments) {
      key <- paste(input$id, method, reference, sep = '|')
      if (!ref[[key]]$class %in% c('FIT', 'NONCONV') ||
          !identical(app[[key]]$class, 'FIT')) next
      tau2 <- scalar_number(app[[key]]$tau2)
      if (!is.finite(tau2) || tau2 < 0) {
        records[[key]] <- list(class = 'REFUSE', message = 'Invalid app tau2.')
        next
      }
      # Same core used by conditional_fit(); versions are checked by the caller
      # once, not hundreds of times. is.null(tau2), never truthiness, selects
      # fixation in fit_record, so sigma2 = 0 is passed through unchanged.
      records[[key]] <- fit_record(input, method, reference, tau2 = tau2)
      if (identical(records[[key]]$class, 'FIT'))
        stopifnot(records[[key]]$tau2 == tau2, records[[key]]$fixed_tau2 == tau2)
    }
  }
  records[sort(names(records))]
}

run_conditional <- function(app_file, reference_file = 'results/reference.json',
                            corpus = 'data/corpus.json', out = NULL) {
  check_versions()
  if (is.null(out)) {
    variant <- sub('^app-(.+)[.]json$', '\\1', basename(app_file))
    if (!variant %in% c('original', 'fixed'))
      stop('Specify --out for an app filename other than app-original/fixed.json.')
    out <- file.path('results', paste0('conditional-', variant, '.json'))
  }
  app <- jsonlite::fromJSON(app_file, simplifyVector = FALSE)
  ref <- jsonlite::fromJSON(reference_file, simplifyVector = FALSE)
  records <- conditional_records(read_corpus(corpus), app, ref)
  write_json_exact(list(records = records, informative_only = FALSE), out)
  cat('Written:', out, '\n')
  invisible(records)
}

if (sys.nframe() == 0L) {
  opt <- parse_options(commandArgs(trailingOnly = TRUE),
    list(app = 'results/app-fixed.json', reference = 'results/reference.json',
         corpus = 'data/corpus.json', out = NULL))
  run_conditional(opt$app, opt$reference, opt$corpus, opt$out)
}
