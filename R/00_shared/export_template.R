# export_template.R - put the template's reference material into the repo as
# CSV, read from the one workbook paths.R points at.
#
# The template workbook lives on OneDrive and is not in git, and nobody
# outside the team can open it. These files are the parts other people need:
#
#   codebook.csv               the readme sheet as it stands
#   location_codes.csv         the registry every location_id is drawn from
#   option_lists.csv           the controlled lists behind the dropdowns
#
# and, in 01_Protocol beside the protocol it belongs to:
#
#   grey_lit_control_vocab.xlsx  every option of every list WITH ITS
#                                DEFINITION, one sheet per list
#
# grey_lit_control_vocab.xlsx is the one people asked for (16 Nov 2026). The
# workbook's lists sheet holds option names only; the definitions sit in the
# readme as one prose cell per field ("1) x: ...; 2) y: ..."), and not for
# every list. This script takes them apart into one row per option, on one
# sheet per list:
#
#   option, definition, source, note
#
# The two country lists share a `countries` sheet, a row per country and a
# column per code.
#
# source names whose vocabulary the definition comes from:
#   Lucy template readme  parsed from the readme's "explanation of options" in
#                         the template workbook, word for word
#   Lucy vocabulary       taken from Lucy's vocabulary workbook on SharePoint
#                         (none yet: the workbook has not been read)
#   Andreea taxonomy      taken as written from the effectiveness review's
#                         Effectiveness/Taxonomy/AdaptationTaxonomy.xlsx
#   proposed              drafted because neither source defines the option;
#                         NOT yet agreed
#   confirmed             a proposed row the template owner has accepted
#   vocab review          the vocabulary review of the documents (Nov 2026):
#                         an option it proposes to ADD (below the template's
#                         options, not in the dropdown), or in synonyms_source,
#                         wordings of an existing option it found
#   ISO code list         an ISO code, defined by the standard it comes from
#   missing               nothing yet
#
# Rows from the template readme and the ISO lists are rebuilt on every run.
# All other rows are hand-maintained IN THE WORKBOOK and carried over untouched, so
# a correction made there survives. If the readme later defines an option
# itself, the readme wins and the note says so.
#
#   Rscript R/00_shared/export_template.R

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", ".."), mustWork = TRUE)
suppressMessages(library(openxlsx))
source(file.path(REPO, "R", "00_shared", "paths.R"))
source(file.path(REPO, "R", "00_shared", "control_vocab.R"))

OUT <- file.path(REPO, "template")
dir.create(OUT, recursive = TRUE, showWarnings = FALSE)
if (!file.exists(TEMPLATE_XLSX)) stop("template workbook not reachable: ", TEMPLATE_XLSX)

clean <- function(df) {
  df[] <- lapply(df, function(x) {
    x <- as.character(x)
    # openxlsx leaves xml:space artefacts on some shared strings
    x <- gsub('^xml:space="preserve">', "", x)
    x <- gsub("[\r\n]+", " ", x)
    trimws(x)
  })
  df[is.na(df)] <- ""
  df
}
drop_empty_rows <- function(df) df[rowSums(df != "") > 0, , drop = FALSE]
say <- function(...) cat(" ", ..., "\n")
write_utf8 <- function(df, name)
  write.csv(df, file.path(OUT, name), row.names = FALSE, fileEncoding = "UTF-8")

## ---- 1. the codebook (the readme sheet) -------------------------------------
rm_raw <- clean(read.xlsx(TEMPLATE_XLSX, sheet = SHEET_README, colNames = FALSE,
                          skipEmptyRows = FALSE, skipEmptyCols = FALSE))
cb <- drop_empty_rows(rm_raw)
cb <- cb[, colSums(cb != "") > 0, drop = FALSE]
names(cb) <- paste0("col", seq_len(ncol(cb)))
write_utf8(cb, "codebook.csv")
say("codebook.csv              ", nrow(cb), "rows")

## ---- 2. the location registry -----------------------------------------------
lc <- drop_empty_rows(clean(read.xlsx(TEMPLATE_XLSX, sheet = SHEET_LOCATIONS)))
write_utf8(lc, "location_codes.csv")
say("location_codes.csv        ", nrow(lc), "rows,", ncol(lc), "columns")

## ---- 3. the option lists ----------------------------------------------------
ls_raw <- clean(read.xlsx(TEMPLATE_XLSX, sheet = SHEET_LISTS, skipEmptyRows = FALSE))
LISTS <- lapply(ls_raw, function(v) v[nzchar(v)])
LISTS <- LISTS[lengths(LISTS) > 0]
long <- do.call(rbind, lapply(names(LISTS), function(n)
  data.frame(list_name = n, option = LISTS[[n]], stringsAsFactors = FALSE)))
write_utf8(long, "option_lists.csv")
say("option_lists.csv          ", nrow(long), "options across", length(LISTS), "lists")

## ---- 4. the controlled vocabulary, one row per option, with its definition --
# The readme's two field tables: the row whose first cell is "field" opens
# one; a blank first cell closes it.
field_table <- function(raw) {
  hdr <- which(tolower(raw[[1]]) == "field")
  out <- list()
  for (h in hdr) {
    r <- h + 1
    while (r <= nrow(raw) && nzchar(raw[r, 1])) {
      out[[length(out) + 1]] <- data.frame(
        field = raw[r, 1], options = raw[r, 3], explanation = raw[r, 4],
        table = which(hdr == h), stringsAsFactors = FALSE)
      r <- r + 1
    }
  }
  do.call(rbind, out)
}
FT <- field_table(rm_raw)

# Which field's "explanation of options" defines which list. Where a list
# serves several fields, the project sheet's wording is the reference (the
# intervention sheet says "definitions as for ...").
LIST_FIELD <- c(
  project_status = "project_status", project_scale = "project_scale",
  adaptation_framing = "adaptation_framing",
  target_beneficiary = "target_beneficiary_project",
  GESI_groups = "GESI_groups_targeted", GESI_approaches = "GESI_approaches",
  finance_reporting_status = "finance_reporting_status",
  budget_basis = "budget_basis", funding_mechanism = "funding_mechanism",
  document_type = "document_type", evidence_depth = "evidence_depth",
  subsector_type = "subsector_type", result_metric = "result_metric",
  result_level = "result_level", result_direction = "result_direction",
  disaggregation = "disaggregation", evidence_methodology = "evidence_methodology",
  text_type = "rationale_text_type", qa_status = "qa_status")

# Example units sit row for row beside result_metric on the lists sheet.
METRIC_UNITS <- if (length(LISTS$result_unit_examples) == length(LISTS$result_metric))
  setNames(LISTS$result_unit_examples, LISTS$result_metric) else character(0)

# ISO code lists are defined by their standard, not by a sentence.
CODE_LISTS <- c("country_name", "country_ISO3", "currency")
# Not a vocabulary: example units, row for row beside result_metric.
SKIP_LISTS <- c("result_unit_examples")

nrm <- function(x) tolower(trimws(gsub("[[:space:]]+", " ", x)))

# Take one explanation cell apart. Returns a definition per option, "" where
# the cell names the option without defining it or does not mention it.
parse_defs <- function(expl, options) {
  out <- setNames(rep("", length(options)), options)
  if (!nzchar(expl)) return(out)
  if (grepl("(^|;\\s*)1\\)\\s", expl)) {
    # "1) label: definition; 2) label: definition"
    parts <- strsplit(gsub("(^|;\\s*)[0-9]+\\)\\s+", "\001", expl), "\001", fixed = TRUE)[[1]]
    parts <- trimws(parts[nzchar(trimws(parts))])
    label <- trimws(sub(":.*$", "", parts))
    def   <- ifelse(grepl(":", parts), trimws(sub("^[^:]*:\\s*", "", parts)), "")
    by_position <- length(parts) == length(options)
    for (i in seq_along(parts)) {
      hit <- which(nrm(options) == nrm(label[i]))
      if (!length(hit)) hit <- which(startsWith(nrm(options), nrm(label[i])))
      if (length(hit) != 1 && by_position) hit <- i
      if (length(hit) == 1) out[hit] <- def[i]
    }
  } else if (grepl("=", expl)) {
    # "yes = ...; no = ...; unclear = ..."
    for (p in trimws(strsplit(expl, ";\\s*")[[1]])) {
      m <- regmatches(p, regexec("^([^=]{1,40}?)\\s*=\\s*(.+)$", p))[[1]]
      if (length(m) == 3) {
        hit <- which(nrm(options) == nrm(m[2]))
        if (length(hit) == 1) out[hit] <- trimws(m[3])
      }
    }
  }
  out
}

vocab <- list()
for (ln in setdiff(names(LISTS), SKIP_LISTS)) {
  opts <- LISTS[[ln]]
  if (ln %in% CODE_LISTS) {
    def <- rep("", length(opts))
    if (ln == "country_ISO3" && length(LISTS$country_name) == length(opts)) def <- LISTS$country_name
    if (ln == "country_name" && length(LISTS$country_ISO3) == length(opts)) def <- LISTS$country_ISO3
    vocab[[ln]] <- data.frame(list = ln, option = opts, definition = def,
      source = "ISO code list",
      note = if (ln == "currency") "ISO 4217" else "ISO 3166-1 alpha-3, African countries",
      synonyms = "", synonyms_source = "", stringsAsFactors = FALSE)
    if (ln == "currency") {
      ex <- parse_defs(FT$explanation[FT$field == "currency"][1], opts)
      hit <- nzchar(ex)
      vocab[[ln]]$definition[hit] <- unname(ex[hit])
      vocab[[ln]]$source[hit] <- "Lucy template readme"
    }
    next
  }
  defs <- setNames(rep("", length(opts)), opts)
  if (ln %in% names(LIST_FIELD)) {
    row <- FT[FT$field == LIST_FIELD[[ln]], , drop = FALSE]
    if (nrow(row)) defs <- parse_defs(row$explanation[1], opts)
  }
  note <- rep("", length(opts))
  vocab[[ln]] <- data.frame(list = ln, option = opts, definition = unname(defs),
    source = ifelse(nzchar(defs), "Lucy template readme", "missing"), note = note,
    synonyms = "", synonyms_source = "", stringsAsFactors = FALSE)
}
vocab <- do.call(rbind, vocab); rownames(vocab) <- NULL

# Carry over the hand-maintained rows from the workbook as it stands. An
# option that has left the list is not carried: it is listed so the loss is
# seen, not silent. (The first build takes them from the CSV this replaced.)
old <- NULL
LEGACY_CSV <- file.path(OUT, "grey_lit_control_vocab.csv")
if (file.exists(VOCAB_XLSX)) {
  old <- read_control_vocab(VOCAB_XLSX)
} else if (file.exists(LEGACY_CSV)) {
  old <- read.csv(LEGACY_CSV, stringsAsFactors = FALSE, encoding = "UTF-8", colClasses = "character")
  old[is.na(old)] <- ""
}
if (!is.null(old)) for (cc in c("synonyms", "synonyms_source")) if (!cc %in% names(old)) old[[cc]] <- ""
if (!is.null(old)) {
  # synonyms are a person's (or the review's) work on every row, whatever the
  # source of the definition: carried over by list and option
  k_all <- paste(old$list, nrm(old$option)); k_new <- paste(vocab$list, nrm(vocab$option))
  hit <- match(k_new, k_all)
  vocab$synonyms[!is.na(hit)] <- old$synonyms[hit[!is.na(hit)]]
  vocab$synonyms_source[!is.na(hit)] <- old$synonyms_source[hit[!is.na(hit)]]
  kept <- old[old$source %in% VOCAB_HAND & nzchar(old$definition), ]
  k_old <- paste(kept$list, nrm(kept$option))
  # options the review proposes to add are not in the template: kept as they are
  add <- kept[kept$source == "vocab review" & !k_old %in% k_new, ]
  kept <- kept[!(kept$source == "vocab review" & !k_old %in% k_new), ]
  k_old <- paste(kept$list, nrm(kept$option))
  gone <- kept[!k_old %in% k_new, ]
  if (nrow(gone)) {
    say("hand-maintained rows whose option is no longer in the workbook:")
    for (i in seq_len(nrow(gone))) say("   ", gone$list[i], "/", gone$option[i])
  }
  for (i in which(k_new %in% k_old)) {
    o <- kept[match(k_new[i], k_old), ]
    u <- if (vocab$list[i] == "result_metric") unname(METRIC_UNITS[vocab$option[i]]) else ""
    if (vocab$source[i] == "missing") {
      vocab$definition[i] <- o$definition; vocab$source[i] <- o$source
      vocab$note[i] <- vocab_hand_note(o$note, u)
    } else if (vocab$source[i] == "Lucy template readme" &&
               nrm(o$definition) != nrm(vocab$definition[i])) {
      vocab$note[i] <- paste0("the template readme now defines this; the earlier ",
                              o$source, " wording was dropped")
    }
  }
}

if (!is.null(old) && nrow(add)) {
  # an option the template has since taken up is no longer an addition
  vocab <- rbind(vocab, add[, names(vocab)])
}

# The vocabulary review of the documents (16-17 Nov 2026): 47 documents of
# eligible projects read against the lists (catalogues/vocabulary/
# vocab_scan_2026-11-16_observations.csv), condensed by hand into
# catalogues/vocabulary/vocab_review_2026-11.csv. Merged in once; after that
# the rows live in the workbook like any hand-maintained row, and running this
# again adds nothing twice.
REVIEW_CSV <- file.path(REPO, "catalogues", "vocabulary", "vocab_review_2026-11.csv")
if (file.exists(REVIEW_CSV)) {
  rv <- read.csv(REVIEW_CSV, stringsAsFactors = FALSE, encoding = "UTF-8", colClasses = "character")
  rv[is.na(rv)] <- ""
  n_syn <- 0; n_new <- 0
  for (i in seq_len(nrow(rv))) {
    k <- which(vocab$list == rv$list[i] & nrm(vocab$option) == nrm(rv$option[i]))
    if (rv$kind[i] == "synonym") {
      if (!length(k)) { say("review synonym for an option not in the list:", rv$list[i], "/", rv$option[i]); next }
      have <- trimws(strsplit(vocab$synonyms[k], "[;|]")[[1]])
      want <- trimws(strsplit(rv$wordings[i], ";", fixed = TRUE)[[1]])
      new  <- want[nzchar(want) & !nrm(want) %in% nrm(have)]
      if (length(new)) {
        vocab$synonyms[k] <- paste(c(have[nzchar(have)], new), collapse = "; ")
        if (!grepl("vocab review", vocab$synonyms_source[k], fixed = TRUE))
          vocab$synonyms_source[k] <- paste(c(vocab$synonyms_source[k][nzchar(vocab$synonyms_source[k])],
                                              "vocab review"), collapse = "; ")
        n_syn <- n_syn + 1
      }
    } else if (rv$kind[i] == "new" && !length(k)) {
      vocab <- rbind(vocab, data.frame(list = rv$list[i], option = rv$option[i],
        definition = rv$definition[i], source = "vocab review",
        note = paste(c(rv$note[i][nzchar(rv$note[i])],
                       "proposed for addition by the vocab review (Nov 2026); not in the template dropdown yet"),
                     collapse = ". "),
        synonyms = "", synonyms_source = "", stringsAsFactors = FALSE))
      n_new <- n_new + 1
    }
  }
  say("vocab review merged:", n_syn, "options given new wordings,", n_new, "options proposed for addition")
}

# synonyms are separated by "; " (builds before 17 Nov 2026 used " | ")
vocab$synonyms <- vapply(strsplit(vocab$synonyms, "[;|]"), function(s) {
  s <- trimws(s); paste(s[nzchar(s)], collapse = "; ") }, character(1))

# The countries sheet: one row per country, a column per code. Name and ISO3
# are the template's own two lists, row for row. ISO2 and the UN regions are
# added from the countrycode package (ISO 3166-1, UN M49) for convenience.
countries <- data.frame(country_name = LISTS$country_name, ISO3 = LISTS$country_ISO3,
                        stringsAsFactors = FALSE)
if (requireNamespace("countrycode", quietly = TRUE)) {
  cc <- function(to) suppressWarnings(countrycode::countrycode(countries$ISO3, "iso3c", to))
  countries$ISO2 <- cc("iso2c")
  countries$UN_subregion <- cc("un.regionsub.name")
  countries$UN_intermediate_region <- cc("un.regionintermediate.name")
  countries[is.na(countries)] <- ""
}
countries$source <- "ISO code list"

tab <- table(vocab$source)
about <- data.frame(
  a = c("Controlled vocabulary of the grey-literature extraction template",
        "", "Built from", "Built on", "",
        "One sheet per list. Columns:", "option", "definition", "synonyms", "synonyms_source", "source", "note", "",
        "source", names(tab), "",
        "Rows shaded yellow are proposed: drafted because no source defines the option.",
        "Rows shaded green, below the template's options, are options the vocab review proposes to add. They are not in the template dropdown, so the pipeline does not use them until they are added to the template.",
        "To accept one, correct the definition if needed and change its source to 'confirmed'.",
        "Rows from the template readme and the ISO lists are rebuilt from the template each time;",
        "all other rows are kept exactly as they stand in this workbook."),
  b = c("", "", "", "", "", "", "", "", "", "", "", "", "", "options", as.character(tab), "", "", "", "", "", ""),
  c = c("", "", basename(TEMPLATE_XLSX), format(Sys.Date()), "", "",
        "the value offered in the template's dropdown",
        "what the option means",
        "other wordings of the same option found in the documents, separated by '; ', given to the coding model with the definition",
        "where the synonyms come from",
        "whose vocabulary the definition comes from",
        "where exactly, or anything a reader should know", "", "meaning",
        vapply(names(tab), function(s) switch(s,
          "Lucy template readme" = "the readme sheet of the template, 'explanation of options', word for word",
          "Lucy vocabulary" = "Keywords_implementation and effectiveness_updated_042026.xlsx",
          "Andreea taxonomy" = "Effectiveness/Taxonomy/AdaptationTaxonomy.xlsx, taken as written",
          "proposed" = "a draft; neither source defines the option; not yet agreed",
          "confirmed" = "a proposed definition the template owner has accepted",
          "vocab review" = "the vocabulary review of the documents, Nov 2026 (47 documents of eligible projects read against the lists); an option proposed for addition",
          "ISO code list" = "ISO 3166-1 country codes and ISO 4217 currency codes",
          "missing" = "no definition yet", ""), character(1)),
        "", "", "", "", "", ""),
  stringsAsFactors = FALSE)

write_control_vocab(vocab, LISTS, countries, about, METRIC_UNITS, VOCAB_XLSX)
say("grey_lit_control_vocab.xlsx", nrow(vocab), "options:",
    paste(names(tab), tab, collapse = ", "))
say("   ", length(openxlsx::getSheetNames(VOCAB_XLSX)), "sheets ->", VOCAB_XLSX)
miss <- vocab[vocab$source == "missing", ]
if (nrow(miss)) {
  say("lists with options still undefined:")
  for (ln in unique(miss$list)) say("   ", ln, ":", sum(miss$list == ln), "of", sum(vocab$list == ln))
}
# Read it back the way the pipeline will, so a workbook that cannot be read
# is found here and not in the middle of a run.
back <- read_control_vocab(VOCAB_XLSX)
stopifnot(nrow(back) == nrow(vocab),
          setequal(paste(back$list, back$option), paste(vocab$list, vocab$option)))

cat("\nwritten to:", OUT, "and", dirname(VOCAB_XLSX), "\nsource workbook:", basename(TEMPLATE_XLSX), "\n")
