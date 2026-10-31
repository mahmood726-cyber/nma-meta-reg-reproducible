# Rscript --no-environ R/tables.R
# Reads the fresh checks produced by validate.R.
source('R/gate_io.R')

write_tables <- function(before, after, inputs, ref, out_dir = 'results') {
  b <- summarise_checks(before)
  a <- summarise_checks(after)
  quantities <- sort(union(b$quantity, a$quantity))
  row <- function(q, bd, ad) {
    data.frame(quantity = q, checks_before = nrow(bd), passed_before = sum(bd$pass),
      checks_after = nrow(ad), passed_after = sum(ad$pass),
      max_difference_before = max_difference(bd$diff),
      max_difference_after = max_difference(ad$diff),
      tolerance = tolerance_label(c(bd$tol, ad$tol)))
  }
  table1 <- do.call(rbind, lapply(quantities, function(q)
    row(q, before[before$quantity == q, , drop = FALSE],
           after[after$quantity == q, , drop = FALSE])))
  # Counts are summed; maxima remain maxima and tolerances remain a set.
  table1 <- rbind(table1, row('TOTAL', before, after))
  ref <- record_map(ref)
  table2 <- do.call(rbind, lapply(inputs, function(input) {
    keys <- unlist(lapply(c('REML', 'ML', 'FE'), function(method)
      paste(input$id, method, input$treatments, sep = '|')), use.names = FALSE)
    if (!all(keys %in% names(ref))) stop('Missing reference configurations: ', input$id)
    classes <- vapply(ref[keys], function(x) x$class, '')
    if (!all(classes %in% c('FIT', 'REFUSE', 'REDUCED', 'NONCONV')))
      stop('Invalid reference classes: ', input$id)
    probe <- vapply(ref[keys], function(x) if (is.null(x$probe_class)) '' else x$probe_class, '')
    data.frame(id = input$id, source = input$source, covariate = input$covariate_name,
      treatments = length(input$treatments),
      studies = length(unique(rows_frame(input$rows)$studlab)),
      supplied_rows = input$supplied_rows, used_rows = input$used_rows,
      configurations = length(keys), FIT = sum(classes == 'FIT'),
      REFUSE = sum(classes == 'REFUSE'), REDUCED = sum(classes == 'REDUCED'),
      NONCONV_fit = sum(classes == 'NONCONV' & probe == 'FIT'),
      NONCONV_unidentifiable = sum(classes == 'NONCONV' & probe != 'FIT'))
  }))
  paths <- file.path(out_dir, c('table1.csv', 'table2.csv'))
  write_gate_csv(table1, paths[1])
  write_gate_csv(table2, paths[2])
  cat('Written:', paste(paths, collapse = ', '), '\n')
  invisible(list(table1 = table1, table2 = table2))
}

if (sys.nframe() == 0L) {
  opt <- parse_options(commandArgs(trailingOnly = TRUE),
    list(before = '.validate-work/checks-original.csv',
         after = '.validate-work/checks-fixed.csv', corpus = 'data/corpus.json',
         reference = '.validate-work/reference.json', 'out-dir' = 'results'))
  read_checks <- function(path)
    read.csv(path, stringsAsFactors = FALSE, check.names = FALSE)
  write_tables(read_checks(opt$before), read_checks(opt$after),
    read_corpus(opt$corpus), read_gate_json(opt$reference), opt[['out-dir']])
}
