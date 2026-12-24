##############################################################################
# vocab_lists.R — the template's controlled vocabularies, in one place.
#
# Until November 2026 this file held the lists as typed strings, transcribed
# from the template readme. A transcription drifts: the 11 November template
# changed seven of the lists and this file would have gone on offering the old
# ones. So the lists are now READ from the workbook paths.R points at, from
# its `lists` sheet (one column per list, the header is the list's name).
# Changing the template changes the pipeline; nothing is retyped.
#
#   OPT   every list, under the workbook's own name: OPT$project_scale,
#         OPT$result_metric, OPT$GESI_groups, ...
#   DEFS  for each list, the definitions as one text for the coding prompt,
#         built from 01_Protocol/grey_lit_control_vocab.xlsx
#   VOCAB that table itself: list, option, definition, source, note
#
# The short names the pipeline used before (scale, beneficiary, doc_type,
# metric, subsector) are kept as aliases of the same vectors, so there is
# still one list behind each name.
#
# A CHANGED LIST RETIRES ITS DECISIONS. vocab_cache.R fingerprints every
# recorded decision from the option list itself, so when the workbook changes
# a spelling or adds an option, the decisions in catalogues/vocab_decisions.csv
# taken under the old list stop matching and those extracts go back to the
# model. That is the intended behaviour, and it now happens without anyone
# editing this file.
#
# Needs REPO, and openxlsx attached by the caller.
##############################################################################

if (!exists("TEMPLATE_XLSX")) source(file.path(REPO, "R", "00_shared", "paths.R"))

template_lists <- function(xlsx = TEMPLATE_XLSX) {
  if (!file.exists(xlsx)) stop("template workbook not reachable: ", xlsx)
  raw <- tryCatch(
    openxlsx::read.xlsx(xlsx, sheet = SHEET_LISTS, skipEmptyRows = FALSE),
    error = function(e) stop("cannot read the lists sheet of ", basename(xlsx),
                             " (is it open in Excel, or not yet downloaded from ",
                             "OneDrive?): ", conditionMessage(e)))
  out <- lapply(raw, function(v) {
    v <- trimws(gsub("[\r\n]+", " ", as.character(v)))
    v[!is.na(v) & nzchar(v)]
  })
  out[lengths(out) > 0]
}

OPT <- template_lists()

# the names the pipeline used before the lists came from the workbook
OPT$scale       <- OPT$project_scale
OPT$beneficiary <- OPT$target_beneficiary
OPT$doc_type    <- OPT$document_type
OPT$metric      <- OPT$result_metric
OPT$subsector   <- OPT$subsector_type
# result_unit is no longer a closed list: the readme says "record the unit as
# stated; units cannot be predetermined". There is deliberately no OPT$unit.

if (!exists("read_control_vocab"))
  source(file.path(REPO, "R", "00_shared", "control_vocab.R"))
VOCAB <- read_control_vocab(VOCAB_XLSX)

# Decision of 17 Nov 2026 (Lolita, pilot v2): the result metrics the vocabulary
# review proposes are ADOPTED before they reach the template, because without
# them more than half of the results were coded 'other' (people trained,
# policies adopted, sub-projects supported ...). They are offered to the coding
# model after the template's own options and before 'other', and
# OPT_PROPOSED keeps the list so an export can mark them. Other lists still
# offer the template's options only. Set VOCAB_ADOPT_PROPOSED=off to go back.
OPT_PROPOSED <- list()
if (!identical(tolower(Sys.getenv("VOCAB_ADOPT_PROPOSED")), "off")) {
  for (.ln in c("result_metric")) {
    .pv <- setdiff(VOCAB$option[VOCAB$list == .ln & VOCAB$source == "vocab review"], OPT[[.ln]])
    if (!length(.pv)) next
    .o <- OPT[[.ln]]; .k <- which(tolower(.o) == "other")
    OPT[[.ln]] <- if (length(.k)) append(.o, .pv, after = .k[1] - 1) else c(.o, .pv)
    OPT_PROPOSED[[.ln]] <- .pv
  }
  OPT$metric <- OPT$result_metric
}

# "option: definition; option: definition" for one list, in list order. An
# option with no definition is given by name alone; nothing is made up here.
# The template's own options are given, plus the proposed options of the lists
# adopted above (result_metric since 17 Nov 2026). Other wordings
# of an option met in the documents follow it as "(also written: ...)".
vocab_defs <- function(list_name) {
  v <- VOCAB[VOCAB$list == list_name, , drop = FALSE]
  v <- v[match(OPT[[list_name]], v$option), , drop = FALSE]
  v <- v[!is.na(v$option), , drop = FALSE]
  syn <- if ("synonyms" %in% names(v)) gsub("[[:space:]]*[;|][[:space:]]*", ", ", v$synonyms) else rep("", nrow(v))
  paste0(ifelse(nzchar(v$definition), paste0(v$option, ": ", v$definition), v$option),
         ifelse(nzchar(syn), paste0(" (also written: ", syn, ")"), ""), collapse = "; ")
}

DEFS <- setNames(lapply(names(OPT), function(n) {
  canon <- c(scale = "project_scale", beneficiary = "target_beneficiary",
             doc_type = "document_type", metric = "result_metric",
             subsector = "subsector_type")
  vocab_defs(if (n %in% names(canon)) canon[[n]] else n)
}), names(OPT))
