##############################################################################
# control_vocab.R — read and write the controlled vocabulary workbook.
#
#   01_Protocol/grey_lit_control_vocab.xlsx
#
# One sheet per list, so a person can open the list they care about and read
# it top to bottom:  option | definition | synonyms | synonyms_source | source | note
# synonyms: other wordings of the same option met in the documents, separated
# by "; " (they are given to the coding model with the definition).
# Rows with source "vocab review" below the template's own options are
# options the vocabulary review of the documents (Nov 2026) proposes to ADD;
# they are not in the template dropdown, so the pipeline does not offer them
# until the template owner accepts them and adds them to the template.
# (result_metric also carries example_units). The country lists share one
# sheet, `countries`, with a row per country and a column per code.
#
# The workbook is the single copy. It sits with the protocol because it is
# part of the method, not of the code: the template owner corrects a
# definition there, changes `proposed` to `confirmed`, and the next run uses
# it. The pipeline reads it through read_control_vocab() and never keeps a
# second copy.
#
# Needs paths.R (VOCAB_XLSX) and openxlsx.
##############################################################################

VOCAB_SOURCES <- c("Lucy template readme", "Lucy vocabulary", "Andreea taxonomy",
                   "proposed", "confirmed", "vocab review", "ISO code list", "missing")
# rows a person maintains; everything else is rebuilt from the template
VOCAB_HAND <- c("Lucy vocabulary", "Andreea taxonomy", "proposed", "confirmed", "vocab review")
VOCAB_COLS <- c("list", "option", "definition", "source", "note", "synonyms", "synonyms_source")

.cv_chr <- function(df) {
  df[] <- lapply(df, function(x) { x <- trimws(as.character(x)); x[is.na(x)] <- ""; x })
  df
}

# Long form: list, option, definition, source, note. Country codes come back
# as the two lists the template has (country_name, country_ISO3), each
# defined by the other.
read_control_vocab <- function(f = VOCAB_XLSX) {
  if (!file.exists(f)) stop("controlled vocabulary not found: ", f,
                            "\n  build it with R/00_shared/export_template.R")
  out <- list()
  for (sh in setdiff(openxlsx::getSheetNames(f), "about")) {
    d <- .cv_chr(openxlsx::read.xlsx(f, sheet = sh, skipEmptyRows = TRUE))
    if (!nrow(d)) next
    if (sh == "countries") {
      src <- if ("source" %in% names(d)) d$source else "ISO code list"
      out[[length(out) + 1]] <- data.frame(list = "country_name", option = d$country_name,
        definition = d$ISO3, source = src, note = "", synonyms = "", synonyms_source = "",
        stringsAsFactors = FALSE)
      out[[length(out) + 1]] <- data.frame(list = "country_ISO3", option = d$ISO3,
        definition = d$country_name, source = src, note = "", synonyms = "", synonyms_source = "",
        stringsAsFactors = FALSE)
      next
    }
    for (cc in c("definition", "source", "note", "synonyms", "synonyms_source"))
      if (!cc %in% names(d)) d[[cc]] <- ""
    note <- d$note
    if ("example_units" %in% names(d))
      note <- ifelse(nzchar(d$example_units),
                     paste0("example units: ", d$example_units,
                            ifelse(nzchar(note), paste0("; ", note), "")), note)
    out[[length(out) + 1]] <- data.frame(list = sh, option = d$option,
      definition = d$definition, source = d$source, note = note, synonyms = d$synonyms,
      synonyms_source = d$synonyms_source, stringsAsFactors = FALSE)
  }
  v <- do.call(rbind, out)
  v[nzchar(v$option), VOCAB_COLS]
}

# The hand-written part of a note, without the "example units: ..." that
# read_control_vocab() puts in front of it for result_metric.
vocab_hand_note <- function(note, units = "") {
  if (nzchar(units)) note <- sub(paste0("example units: ", units), "", note, fixed = TRUE)
  trimws(sub("^(;\\s*)+", "", trimws(note)))
}

# vocab: the long form, notes WITHOUT example units. lists: named list of
# option vectors. countries: data frame for the countries sheet. about: a
# data frame of text. metric_units: example units named by result_metric option.
write_control_vocab <- function(vocab, lists, countries, about, metric_units = character(0),
                                f = VOCAB_XLSX) {
  wb <- openxlsx::createWorkbook()
  head_st <- openxlsx::createStyle(textDecoration = "bold", fgFill = "#D9E1F2",
                                   border = "bottom", wrapText = TRUE, valign = "top")
  wrap_st <- openxlsx::createStyle(wrapText = TRUE, valign = "top")
  prop_st <- openxlsx::createStyle(fgFill = "#FFF2CC", wrapText = TRUE, valign = "top")
  revw_st <- openxlsx::createStyle(fgFill = "#E2EFDA", wrapText = TRUE, valign = "top")

  openxlsx::addWorksheet(wb, "about")
  openxlsx::writeData(wb, "about", about, colNames = FALSE)
  openxlsx::setColWidths(wb, "about", cols = 1:4, widths = c(30, 12, 70, 40))
  openxlsx::addStyle(wb, "about", wrap_st, rows = 1:(nrow(about) + 1), cols = 1:4, gridExpand = TRUE)

  sheet <- function(name, d, widths) {
    openxlsx::addWorksheet(wb, name)
    openxlsx::writeData(wb, name, d, headerStyle = head_st)
    openxlsx::setColWidths(wb, name, cols = seq_along(d), widths = widths)
    openxlsx::addStyle(wb, name, wrap_st, rows = 2:(nrow(d) + 1), cols = seq_along(d),
                       gridExpand = TRUE)
    openxlsx::freezePane(wb, name, firstRow = TRUE)
    if ("source" %in% names(d)) {
      p <- which(d$source == "proposed")
      if (length(p)) openxlsx::addStyle(wb, name, prop_st, rows = p + 1, cols = seq_along(d),
                                        gridExpand = TRUE)
      p <- which(d$source == "vocab review")
      if (length(p)) openxlsx::addStyle(wb, name, revw_st, rows = p + 1, cols = seq_along(d),
                                        gridExpand = TRUE)
      openxlsx::dataValidation(wb, name, cols = which(names(d) == "source"),
        rows = 2:(nrow(d) + 200), type = "list",
        value = paste0('"', paste(setdiff(VOCAB_SOURCES, "missing"), collapse = ","), '"'))
    }
  }

  # Sheets are added in alphabetical order, with the countries among them.
  # (Reordering afterwards with worksheetOrder() leaves the file unreadable to
  # some readers: the drawing parts keep their old numbering.)
  todo <- setdiff(names(lists), c("country_name", "country_ISO3", "result_unit_examples"))
  todo <- c(todo, "countries")
  for (ln in todo[order(tolower(todo))]) {
    if (ln == "countries") { sheet("countries", countries, c(34, 8, 8, 24, 26, 16)); next }
    v <- vocab[vocab$list == ln, , drop = FALSE]
    # the template's options in dropdown order, then the options proposed for
    # addition (not in the dropdown) below them
    extra <- v[!v$option %in% lists[[ln]], , drop = FALSE]
    v <- rbind(v[match(lists[[ln]], v$option), , drop = FALSE], extra)
    d <- data.frame(option = v$option, definition = v$definition, stringsAsFactors = FALSE)
    if (ln == "result_metric") {
      d$example_units <- unname(metric_units[v$option])
      d$example_units[is.na(d$example_units)] <- ""
    }
    d$synonyms <- v$synonyms; d$synonyms_source <- v$synonyms_source
    d$source <- v$source; d$note <- v$note
    sheet(ln, d, if (ln == "result_metric") c(34, 70, 34, 50, 16, 16, 50) else c(40, 80, 50, 16, 16, 50))
  }
  openxlsx::saveWorkbook(wb, f, overwrite = TRUE)
  invisible(f)
}
