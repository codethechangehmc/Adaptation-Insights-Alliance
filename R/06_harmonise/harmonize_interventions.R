##############################################################################
# harmonize_interventions.R - SESSION 2 for the project_intervention-specific
# sheet of the 11 November 2026 template (47 columns, one row per RESULT).
#
# Renamed from harmonize_locations.R on 16 Nov 2026. Joins three Session 1
# files of one run:
#   s1int_rows_<stamp>.csv       interventions with the results tied to them
#                                (extract_interventions.R)
#   s1int_locations_<stamp>.csv  the places the project worked
#   session1_results_<stamp>.csv every result of the document (extract_verbatim.R)
# and the harmonised general sheet of the same documents (harmonize.R), which
# gives each document its project_code, title and lead.
#
# Rows (template steps 5 and 6):
#   * one row per result of an intervention, the intervention repeated;
#   * an intervention with no result keeps one row with empty result columns;
#   * a result the document reports for the whole project, tied to no
#     intervention, is a row with intervention_id 'project-level'. A result
#     already tied to an intervention (same document, value and page) is not
#     repeated as project-level.
# Ids: intervention_id = project_code-I01.., result_id = project_code-R01..,
# location codes project-specific (project_code.1, .2 ...; template location
# code procedure). New locations are PROPOSED in proposed_new_locations.csv
# with coordinates copied from a registered place of the same name and
# country, or 'no data' - never estimated.
# Coded fields: rule first, then one batched model call per field; an answer
# outside the list is 'other' with the wording in notes. Every extracted field
# has a <field>_source column (quote, page, fact-check verdict).
#
# Usage:
#   Rscript R/06_harmonise/harmonize_interventions.R [s1int_rows_....csv]
#   GENERAL_CSV=<harmonized_*.csv>   the general sheet of the same documents
#                                     (default: the newest in EXTRACT_OUT_DIR)
#   HARMONIZE_DRY=1                   rules and decision cache only
##############################################################################

suppressPackageStartupMessages({
  library(ellmer); library(jsonlite); library(readr); library(openxlsx)
})

MODEL <- Sys.getenv("HARMONIZE_MODEL", Sys.getenv("EXTRACT_MODEL", "gpt-5-mini"))
MODEL_TAG <- gsub("[^a-z0-9]+", "-", tolower(MODEL))
HARM_VERSION <- "int-s2-v1.5"   # v1.5 (17 Nov 2026, late): a value must be printed in its own quote; a row whose value is not there (computed, mistyped, taken from another passage) is set aside for review. v1.4 (17 Nov 2026, after test run 3): in a project with a final document, a mid-term value is kept only as the earlier value of ONE final result (matched on wording, one to one); a mid-term figure with no final counterpart goes to a review list and is not written as a result (Morocco gave 68 mid-term rows, most unlinked or linked to the wrong result). A statement without a number that only names the project's own report, poster, press coverage, study tour or office equipment is not a result. v1.3 (17 Nov 2026, after test run 2): results without a number are merged when they read alike, and one whose quote is not on the page is dropped. v1.2 (17 Nov 2026, after the pilot v2 test run): one result, one row (results assigned by the intervention pass are read once, repeats inside a project are merged, mid-term values are kept as earlier values); links between results (part_of_result, relation); result_unit_standard; yes/no baselines and targets emptied; group values in one form; the lists to review are copied into the run folder. v1.1 (17 Nov 2026, pilot v2 review): location_count of the general sheet computed here from the coded locations that carry a result (lowest level only); result year falls back to the closing year, flagged; disaggregation is social only. v1.0 (16 Nov 2026): intervention-specific sheet of the 11 Nov template; previous history (loc-s2-v1.x) under harmonize_locations.R
DRY <- nzchar(Sys.getenv("HARMONIZE_DRY"))
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"),
              file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(p)) { readRenviron(p); break }

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
source(file.path(REPO, "R", "00_shared", "paths.R"))
OUT_DIR <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction"))
INT_DIR <- Sys.getenv("INT_OUT_DIR", file.path(OUT_DIR, "interventions"))

newest <- function(dir, rx) {
  fs <- list.files(dir, pattern = rx, full.names = TRUE)
  if (length(fs)) fs[which.max(file.mtime(fs))] else NA_character_
}
args <- commandArgs(trailingOnly = TRUE)
S1_ROWS <- if (length(args)) args[1] else newest(INT_DIR, "^s1int_rows_.*\\.csv$")
stopifnot("no s1int_rows CSV found - run extract_interventions.R first" = !is.na(S1_ROWS))
S1_LOCS <- { w <- sub("s1int_rows_", "s1int_locations_", S1_ROWS); if (file.exists(w)) w else newest(dirname(S1_ROWS), "^s1int_locations_.*\\.csv$") }
GEN_CSV <- { e <- Sys.getenv("GENERAL_CSV", ""); if (nzchar(e)) e else newest(OUT_DIR, "^harmonized_.*\\.csv$") }
stopifnot("no harmonized_*.csv (general sheet) found - run harmonize.R first" = !is.na(GEN_CSV))
rd <- function(f) { if (is.na(f) || !file.exists(f)) return(NULL)
  d <- read.csv(f, stringsAsFactors = FALSE, colClasses = "character", check.names = FALSE); d[is.na(d)] <- ""; d }
rows <- rd(S1_ROWS); locs <- rd(S1_LOCS); gen <- rd(GEN_CSV)
# the general sheet names its Session 1 file; its results file has the same stamp
S1_GEN <- file.path(dirname(GEN_CSV), gen$session1_file[1])
S1_RES <- sub("session1_", "session1_results_", S1_GEN)
s1g <- rd(S1_GEN); res <- rd(S1_RES)
cat("intervention rows:", S1_ROWS, "\nlocations:        ", S1_LOCS, "\ngeneral sheet:    ", GEN_CSV,
    "\nproject results:  ", if (is.null(res)) "(none found)" else S1_RES, if (DRY) "\n(dry: rules and decision cache only)", "\n")

source(file.path(REPO, "R", "00_shared", "clean_fields.R"))
source(file.path(REPO, "R", "00_shared", "vocab_cache.R"))
source(file.path(REPO, "R", "00_shared", "loc_rules.R"))
source(file.path(REPO, "R", "00_shared", "vocab_lists.R"))
`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a
squash <- function(x) trimws(gsub("[[:space:]]+", " ", as.character(x)))
NR <- "not reported"

# ---------------------------------------------- document -> project ----------
doc2proj <- list()
for (i in seq_len(nrow(gen))) for (d in trimws(strsplit(gen$documents[i], ";")[[1]]))
  if (nzchar(d)) doc2proj[[d]] <- i
proj_of <- function(doc) { k <- doc2proj[[doc]]; if (is.null(k)) NA_integer_ else k }
docinfo <- function(doc, field) {
  if (is.null(s1g) || !field %in% names(s1g)) return("")
  v <- s1g[[field]][s1g$document == doc]; if (length(v)) v[1] else ""
}

# ------------------------------------------------ the model, batched ---------
llm_choose <- function(what, texts, vocab, defs = "") {
  out <- rep("", length(texts))
  idx <- which(nzchar(texts))
  if (!length(idx)) return(out)
  cache <- vocab_cache_load(REPO, what, vocab)
  k <- vapply(texts[idx], vocab_key, character(1), USE.NAMES = FALSE)
  got <- k %in% names(cache)
  if (any(got)) {
    h <- unname(cache[k[got]]); h[toupper(h) == "NOT STATED"] <- ""
    h[startsWith(h, "CANDIDATE")] <- "OTHER"
    out[idx[got]] <- h
    cat(sprintf("  %-22s %d of %d from the decision cache\n", substr(what, 1, 22), sum(got), length(idx)))
  }
  idx <- idx[!got]
  if (!length(idx)) return(out)
  if (DRY) { cat(sprintf("  %-22s %d left open (dry run)\n", substr(what, 1, 22), length(idx))); return(out) }
  if (length(idx) > 60) {   # batches of 60, so one answer never has to hold hundreds of items
    for (ch in split(idx, ceiling(seq_along(idx) / 60))) out[ch] <- llm_choose(what, texts[ch], vocab, defs)
    return(out)
  }
  chat <- chat_openai(model = MODEL, system_prompt = paste(
    "You classify grey-literature extraction snippets into a fixed vocabulary.",
    "Choose EXACTLY one value per item, from the list given. If the snippet does",
    "not actually state this field, answer exactly 'NOT STATED'. If it states the",
    "field but no value fits, answer 'OTHER'. Never force a bad fit."))
  prompt <- paste0("VOCABULARY for ", what, ":\n", paste("-", vocab, collapse = "\n"),
    if (nzchar(defs)) paste0("\n\nDEFINITIONS:\n", defs) else "", "\n\nITEMS:\n",
    paste0("[", seq_along(idx), "] ", substr(texts[idx], 1, 300), collapse = "\n"),
    "\n\nReturn one choice per item id.")
  r <- tryCatch(chat$chat_structured(prompt, type = type_array(items = type_object(
    idx = type_integer("The item id in brackets."),
    choice = type_string("One vocabulary value verbatim, 'OTHER' or 'NOT STATED'.")))),
    error = function(e) { warning(what, ": ", conditionMessage(e)); NULL })
  if (is.null(r)) return(out)
  if (is.data.frame(r)) r <- lapply(seq_len(nrow(r)), function(i) as.list(r[i, ]))
  remembered <- rep("NOT STATED", length(idx))
  for (x in r) {
    j <- suppressWarnings(as.integer(x$idx)); if (is.na(j) || j < 1 || j > length(idx)) next
    ch <- trimws(as.character(x$choice))
    if (identical(toupper(ch), "NOT STATED")) next
    hit <- vocab[tolower(vocab) == tolower(ch)]
    if (length(hit)) { out[idx[j]] <- hit[1]; remembered[j] <- hit[1] }
    else { out[idx[j]] <- "OTHER"; remembered[j] <- "CANDIDATE: other" }
  }
  vocab_cache_save(REPO, what, vocab, texts[idx], remembered)
  out
}
# rule, then model; OTHER becomes 'other' with the wording returned for notes
code_field <- function(what, texts, vocab, defs = "", det = NULL) {
  v <- if (is.null(det)) rep("", length(texts)) else vapply(texts, function(t) if (nzchar(t)) det(t) else "", character(1), USE.NAMES = FALSE)
  v[!v %in% vocab] <- ""
  exact <- vocab[match(tolower(trimws(texts)), tolower(vocab))]
  v[!nzchar(v) & !is.na(exact)] <- exact[!nzchar(v) & !is.na(exact)]
  open <- !nzchar(v) & nzchar(texts)
  if (any(open)) v[open] <- llm_choose(what, texts[open], vocab, defs)
  other <- ifelse(v == "OTHER", paste0(what, " 'other': ", substr(squash(texts), 1, 120)), "")
  if (!"other" %in% vocab) v[v == "OTHER"] <- "" else v[v == "OTHER"] <- "other"
  list(value = v, other = other)
}
code_multi <- function(what, texts, vocab, defs = "", det = NULL) {
  items <- lapply(texts, function(s) { s <- trimws(strsplit(s, "\\s*;\\s*")[[1]]); s[nzchar(s)] })
  flat <- unique(unlist(items))
  if (!length(flat)) return(list(value = rep("", length(texts)), other = rep("", length(texts))))
  cf <- code_field(what, flat, vocab, defs, det)
  lk <- setNames(cf$value, flat); ot <- setNames(cf$other, flat)
  list(value = vapply(items, function(v) { ch <- unique(unname(lk[v])); ch <- ch[nzchar(ch)]
                        paste(c(setdiff(ch, "other"), intersect(ch, "other")), collapse = "; ") }, character(1)),
       other = vapply(items, function(v) paste(unique(ot[v][nzchar(ot[v])]), collapse = "; "), character(1)))
}

# --------------------------- intervention rows + project-level results -------
rows$proj <- vapply(rows$document, proj_of, integer(1))
miss <- is.na(rows$proj)
if (any(miss)) cat("  ", sum(miss), "intervention row(s) from documents not in the general sheet were left out:",
                   paste(unique(rows$document[miss]), collapse = "; "), "\n")
rows <- rows[!miss, , drop = FALSE]
rows$scope_level <- "intervention-level"
# results the intervention pass assigned (int-v1.1): the row carries only the
# number; the result is read here from session1_results, so it exists once
if (!"s1_result_no" %in% names(rows)) rows$s1_result_no <- ""
ref_used <- character(0)
if (!is.null(res) && nrow(res)) for (cc in c("qualitative", "relation", "part_of")) if (!cc %in% names(res)) res[[cc]] <- ""
if (!is.null(res) && nrow(res) && any(nzchar(rows$s1_result_no))) {
  rkey <- paste(res$document, res$result_no_doc)
  for (f in c("status", "metric_stated", "indicator_level", "scope", "component", "value_check", "quote_check",
              "qualitative", "relation", "part_of")) if (!f %in% names(rows)) rows[[f]] <- ""
  gone <- rep(FALSE, nrow(rows))
  for (i in which(nzchar(rows$s1_result_no))) {
    k <- match(paste(rows$document[i], rows$s1_result_no[i]), rkey)
    if (is.na(k) || rkey[k] %in% ref_used) { gone[i] <- TRUE; next }   # unknown number, or already assigned
    ref_used <- c(ref_used, rkey[k])
    rows$result_stated[i] <- if (nzchar(res$result_quote[k])) res$result_quote[k] else res$metric_stated[k]
    for (f in c("result_quote", "value", "value_qualifier", "unit_stated", "baseline", "target", "year", "value_type",
                "category", "disaggregated", "methodology_stated", "evidence_source_stated", "page", "status",
                "metric_stated", "indicator_level", "scope", "component", "value_check", "quote_check",
                "qualitative", "relation", "part_of")) if (f %in% names(res)) rows[[f]][i] <- res[[f]][k]
    rows$result_no[i] <- paste0("s", res$result_no_doc[k])
  }
  # an intervention keeps a row even when every number it gave was unusable
  for (key in unique(paste(rows$document, rows$intervention_no)[gone])) {
    k <- which(paste(rows$document, rows$intervention_no) == key)
    if (all(gone[k])) { gone[k[1]] <- FALSE; rows$s1_result_no[k[1]] <- "" }
  }
  rows <- rows[!gone, , drop = FALSE]
  cat("  results assigned to interventions by number:", length(ref_used), "\n")
}
pl <- if (!is.null(res) && nrow(res)) {
  res$proj <- vapply(res$document, proj_of, integer(1))
  res <- res[!is.na(res$proj), , drop = FALSE]
  res <- res[!paste(res$document, res$result_no_doc) %in% ref_used, , drop = FALSE]
  # a result already tied to an intervention (same document, value and page)
  # is not repeated as a project-level result
  tied <- paste(rows$document, gsub("[^0-9.]", "", rows$value), rows$page)
  res <- res[!paste(res$document, gsub("[^0-9.]", "", res$value), res$page) %in% tied[nzchar(rows$value)], , drop = FALSE]
  if (nrow(res)) data.frame(
    proj = res$proj, document = res$document, intervention_no = "", scope_level = "project-level",
    intervention_stated = "", intervention_quote = "", intervention_page = "", locations = "", countries = "",
    subsector_stated = "", rationale_climate = "", rationale_nonclimate = "", rationale_stated = "", rationale_page = "",
    target_beneficiary_stated = "", target_beneficiary_page = "", GESI_stated = "", GESI_groups = "", GESI_page = "",
    result_stated = ifelse(nzchar(res$result_quote), res$result_quote, res$metric_stated),
    result_quote = res$result_quote, value = res$value, value_qualifier = res$value_qualifier,
    unit_stated = res$unit_stated, baseline = res$baseline, target = res$target, year = res$year,
    value_type = res$value_type, category = res$category, disaggregated = res$disaggregated,
    methodology_stated = res$methodology_stated, evidence_source_stated = res$evidence_source_stated,
    page = res$page, result_no = res$result_no_doc, row_flags = "", status = res$status,
    metric_stated = res$metric_stated, indicator_level = res$indicator_level, scope = res$scope, component = res$component,
    value_check = res$value_check, quote_check = res$quote_check, intervention_check = "", rationale_check = "",
    qualitative = res$qualitative, relation = res$relation, part_of = res$part_of,
    stringsAsFactors = FALSE) else NULL
} else NULL
for (cc in c("status", "metric_stated", "indicator_level", "scope", "component")) if (!cc %in% names(rows)) rows[[cc]] <- ""
d <- dplyr::bind_rows(rows, pl)
d[is.na(d)] <- ""
cat("  rows: ", sum(d$scope_level == "intervention-level"), " intervention-level, ",
    sum(d$scope_level == "project-level"), " project-level\n", sep = "")

# ============ one result, one row (17 Nov 2026, after the pilot v2 test run) ==
# The test run gave 497 result rows where the gold standard has 224: 147 were
# the same result reported twice (by the two passes, by the summary and the
# table, by two documents of one project), 26 were mid-term values beside the
# final ones. Three rules, applied here before the ids are given:
#  1. a result the intervention pass ASSIGNED (s1_result_no) is read from
#     session1_results, so it exists once (done above);
#  2. inside a project, two rows with the same value that count the same kind
#     of thing and read alike are one result: the row from the main document,
#     tied to an intervention, with a baseline or target, is kept;
#  3. in a project with a final and a mid-term document, the final document's
#     values are the results; a mid-term value is kept as 'earlier value of'.
for (cc in c("relation", "part_of", "qualitative", "s1_result_no")) if (!cc %in% names(d)) d[[cc]] <- ""
d$rowkey <- seq_len(nrow(d))
d$unit_std <- vapply(seq_len(nrow(d)), function(i) unit_standard(d$unit_stated[i], d$value[i]), character(1))
d$repeat_note <- ""; d$link_key <- NA_integer_
.vnum <- suppressWarnings(as.numeric(d$value))
.stop <- c("the", "and", "for", "with", "from", "that", "this", "were", "was", "has", "have", "been", "number", "total",
           "percentage", "project", "des", "les", "pour", "dans", "une", "par")
.tok <- lapply(seq_len(nrow(d)), function(i) {
  w <- strsplit(gsub("[^a-z0-9]+", " ", tolower(paste(d$metric_stated[i], d$result_stated[i], d$unit_stated[i]))), " ")[[1]]
  unique(w[nchar(w) > 2 & !w %in% .stop & !grepl("^[0-9]+$", w)])
})
.sim <- function(i, j) { a <- .tok[[i]]; b <- .tok[[j]]; if (!length(a) || !length(b)) 0 else length(intersect(a, b)) / length(union(a, b)) }
.main <- if ("main_document" %in% names(gen)) gen$main_document[d$proj] else rep("", nrow(d))
.is_main <- !nzchar(.main) | d$document == .main
.doctype <- tolower(vapply(d$document, function(x) paste(docinfo(x, "document_type_stated"), x), character(1)))
.is_mid <- grepl("mid-?term|\\bmtr\\b|interim|mi-parcours|revue . mi", .doctype)
.drop <- rep(FALSE, nrow(d))
.midterm_unlinked <- integer(0); .deliverable <- integer(0); .notprinted <- integer(0)
d$result_stated <- sub("\\s*\\(qualitative\\)\\.?\\s*$", "", d$result_stated, ignore.case = TRUE)
for (pj in unique(d$proj)) {
  idx <- which(d$proj == pj & nzchar(d$value) & !is.na(.vnum))
  if (length(idx) < 2) next
  idx <- idx[order(!.is_main[idx], d$scope_level[idx] != "intervention-level",
                   !(nzchar(d$baseline[idx]) | nzchar(d$target[idx])), idx)]
  for (a in seq_along(idx)) {
    i <- idx[a]
    if (.drop[i]) next
    for (j in idx[-seq_len(a)]) {
      if (.drop[j]) next
      if (abs(.vnum[i] - .vnum[j]) > 1e-9 * max(1, abs(.vnum[i]))) next
      ui <- d$unit_std[i]; uj <- d$unit_std[j]
      if (ui != uj && !(ui %in% c("", "number") || uj %in% c("", "number"))) next
      # two parts of different totals are different rows even when equal
      if (nzchar(d$part_of[i]) && nzchar(d$part_of[j]) && tolower(d$part_of[i]) != tolower(d$part_of[j])) next
      samepage <- d$document[i] == d$document[j] && d$page[i] == d$page[j]
      dg <- gsub("[^0-9]", "", d$value[i])
      distinctive <- nchar(dg) >= 4 && !grepl("00$", dg)
      # Two different results can share a value (three indicators at 80,256 in
      # the Ethiopia form; 168 farmers trained, insured and linked to sites in
      # Namibia), so the value alone never merges: the wording has to agree.
      # A distinctive figure needs less agreement than a small or round one,
      # and a zero or a percentage needs the most.
      sm <- .sim(i, j)
      need <- if (.vnum[i] == 0 || ui == "%" || uj == "%") 0.6 else if (distinctive) 0.25 else 0.4
      if (samepage) need <- need - 0.1
      if (sm < need) next
      .drop[j] <- TRUE
      for (f in c("baseline", "target", "year", "disaggregated", "methodology_stated", "evidence_source_stated", "result_quote"))
        if (!nzchar(d[[f]][i]) && nzchar(d[[f]][j])) d[[f]][i] <- d[[f]][j]
      d$repeat_note[i] <- paste(Filter(nzchar, c(d$repeat_note[i],
        paste0("p. ", d$page[j], if (d$document[j] != d$document[i]) paste0(" of ", substr(d$document[j], 1, 40)) else ""))), collapse = "; ")
    }
  }
  # mid-term values of a project that has a final document (int-s2-v1.4):
  # the final document's values are the results. A mid-term value is kept only
  # as the earlier value of ONE final result, matched on the indicator's
  # wording; each final result takes at most one earlier value per document.
  # A mid-term figure with no final counterpart is progress reporting: it is
  # not written as a result and goes to the review list.
  docs <- unique(d$document[d$proj == pj])
  if (length(docs) > 1 && any(.is_main[d$proj == pj])) {
    mid <- which(d$proj == pj & !.is_main & .is_mid & !.drop & (nzchar(d$value) | nzchar(d$result_stated)))
    fin <- which(d$proj == pj & .is_main & !.drop & nzchar(d$value) & !nzchar(d$relation))
    pairs <- NULL
    for (j in mid[nzchar(d$value[mid])]) for (i in fin) {
      if (!(d$unit_std[i] == d$unit_std[j] || d$unit_std[i] %in% c("", "number") || d$unit_std[j] %in% c("", "number"))) next
      s <- .sim(i, j)
      if (s >= 0.5) pairs <- rbind(pairs, c(j, i, s))
    }
    taken <- character(0); linked <- integer(0)
    if (!is.null(pairs)) for (k in order(-pairs[, 3])) {
      j <- pairs[k, 1]; i <- pairs[k, 2]; key <- paste(d$document[j], i)
      if (j %in% linked || key %in% taken) next
      linked <- c(linked, j); taken <- c(taken, key)
      d$relation[j] <- "earlier value of"; d$part_of[j] <- ""; d$link_key[j] <- d$rowkey[i]
    }
    for (j in setdiff(mid, linked)) { .drop[j] <- TRUE; .midterm_unlinked <- c(.midterm_unlinked, j) }
  }
}
# results without a number: the same achievement stated twice is one row, and
# a statement whose quote is not on the page does not stand (int-s2-v1.3)
for (pj in unique(d$proj)) {
  tx <- which(d$proj == pj & !nzchar(d$value) & nzchar(d$result_stated) & !.drop)
  for (i in tx) if (identical(d$quote_check[i], "NOT FOUND")) .drop[i] <- TRUE
  for (i in tx) if (!.drop[i] && text_is_own_deliverable(d$result_stated[i])) { .drop[i] <- TRUE; .deliverable <- c(.deliverable, i) }
  tx <- tx[!.drop[tx]]
  tx <- tx[order(!.is_main[tx], d$scope_level[tx] != "intervention-level", tx)]
  for (a in seq_along(tx)) { i <- tx[a]; if (.drop[i]) next
    for (j in tx[-seq_len(a)]) if (!.drop[j] && .sim(i, j) >= 0.5) .drop[j] <- TRUE }
}
# an intervention must keep a row: when all its results were repeats of rows
# kept elsewhere, its first row stays with the result cells emptied
for (key in unique(paste(d$document, d$intervention_no)[d$scope_level == "intervention-level"])) {
  k <- which(paste(d$document, d$intervention_no) == key & d$scope_level == "intervention-level")
  if (length(k) && all(.drop[k])) {
    .drop[k[1]] <- FALSE
    for (f in c("result_stated", "result_quote", "value", "value_qualifier", "unit_stated", "baseline", "target", "year",
                "value_type", "category", "disaggregated", "methodology_stated", "evidence_source_stated", "relation", "part_of"))
      d[[f]][k[1]] <- ""
  }
}
# a value has to be printed in its own quote (int-s2-v1.5). The statement is
# used only when the model gave no quote and the value was verified on the page.
for (i in which(!.drop & nzchar(d$value) & !is.na(.vnum))) {
  if (.vnum[i] == 0 && nzchar(trimws(d$target[i]))) next        # a zero against a stated target
  q <- d$result_quote[i]
  if (!nzchar(trimws(q)) && identical(d$value_check[i], "verified")) q <- d$result_stated[i]
  if (!value_in_quote(d$value[i], q)) {
    # a quote that holds no number at all is the label of a table row (World
    # Bank results frameworks): the value verified on the page stands
    if (!length(quote_numbers(q)) && d$value_check[i] %in% c("verified", "found_other_page")) next
    .drop[i] <- TRUE; .notprinted <- c(.notprinted, i)
  }
}
# what was set aside is kept for review, never lost silently
local({
  k <- c(.midterm_unlinked, .deliverable, .notprinted)
  if (!length(k)) return(invisible())
  cols <- intersect(c("document", "page", "value", "unit_stated", "metric_stated", "result_stated", "result_quote"), names(d))
  out <- cbind(reason = c(rep("mid-term figure with no counterpart in the final document", length(.midterm_unlinked)),
                          rep("the project's own deliverable, not a result", length(.deliverable)),
                          rep("value not printed in its quote", length(.notprinted))),
               project = d$proj[k], d[k, cols, drop = FALSE])
  for (dir in c(INT_DIR, file.path(OUT_DIR, "lists_for_review"))) {
    dir.create(dir, recursive = TRUE, showWarnings = FALSE)
    readr::write_csv(out, file.path(dir, "results_set_aside.csv"))
  }
  cat("  set aside for review: ", length(.midterm_unlinked), " mid-term figure(s) with no final counterpart, ",
      length(.deliverable), " own deliverable(s), ", length(.notprinted),
      " value(s) not printed in their quote -> results_set_aside.csv\n", sep = "")
})
cat("  one result, one row: ", sum(.drop), " repeated row(s) merged; ", sum(d$relation == "earlier value of" & !.drop),
    " mid-term value(s) kept as earlier values\n", sep = "")
d <- d[!.drop, , drop = FALSE]


# ------------------------------------------------------------ ids ------------
d$project_code <- gen$project_code[d$proj]
d <- d[order(d$project_code, d$scope_level == "project-level", d$document,
             suppressWarnings(as.integer(d$intervention_no)), suppressWarnings(as.integer(d$result_no))), , drop = FALSE]
d$intervention_id <- ""; d$result_id <- ""
for (pc in unique(d$project_code)) {
  k <- which(d$project_code == pc)
  ivk <- k[d$scope_level[k] == "intervention-level"]
  # the same intervention described in two documents of a project is one
  ikey <- tolower(squash(paste(d$intervention_stated[ivk], d$locations[ivk])))
  ukey <- unique(ikey)
  d$intervention_id[ivk] <- sprintf("%s-I%02d", pc, match(ikey, ukey))
  d$intervention_id[k[d$scope_level[k] == "project-level"]] <- "project-level"
  hasr <- k[nzchar(d$value[k]) | nzchar(d$result_stated[k])]
  d$result_id[hasr] <- sprintf("%s-R%02d", pc, seq_along(hasr))
}
d$result_scope <- ifelse(d$intervention_id == "project-level", "project-level", "intervention-level")
d$result_seq <- ""
for (iv in unique(paste(d$project_code, d$intervention_id))) {
  k <- which(paste(d$project_code, d$intervention_id) == iv & nzchar(d$result_id))
  d$result_seq[k] <- as.character(seq_along(k))
}
notes <- rep("", nrow(d))
addn <- function(msgs) { k <- which(nzchar(msgs)); notes[k] <<- ifelse(nzchar(notes[k]), paste(notes[k], msgs[k], sep = " | "), msgs[k]) }
addn(d$row_flags)

# ---- links between results (template proposal of 17 Nov 2026) ----------------
# part_of_result holds the result_id a row belongs to; relation says how:
# 'part of' a printed total, 'other measure of' the same thing, 'earlier value
# of' a final value, 'conflicting figure for' a second value of the same result.
# A row with relation empty stands on its own: those are the rows to count.
d$part_of_result <- ""
.normm <- function(x) trimws(gsub("[^a-z0-9]+", " ", tolower(x)))
for (i in which(nzchar(d$relation) & nzchar(d$result_id))) {
  tgt <- NA_integer_
  if (!is.na(d$link_key[i])) tgt <- match(d$link_key[i], d$rowkey)
  if (is.na(tgt) && nzchar(d$part_of[i])) {
    cand <- which(d$project_code == d$project_code[i] & d$document == d$document[i] & nzchar(d$result_id) &
                  seq_len(nrow(d)) != i & !nzchar(d$relation))
    if (length(cand)) {
      hit <- cand[.normm(d$metric_stated[cand]) == .normm(d$part_of[i])]
      if (!length(hit)) {
        pt <- strsplit(.normm(d$part_of[i]), " ")[[1]]
        s <- vapply(cand, function(j) { mt <- strsplit(.normm(paste(d$metric_stated[j], d$result_stated[j])), " ")[[1]]
          length(intersect(pt, mt)) / max(1, length(pt)) }, numeric(1))
        if (max(s) >= 0.7) hit <- cand[which.max(s)]
      }
      if (length(hit)) tgt <- hit[1]
    }
  }
  if (!is.na(tgt) && nzchar(d$result_id[tgt])) d$part_of_result[i] <- d$result_id[tgt]
  else if (d$relation[i] != "earlier value of") {
    # a link that cannot be resolved is not kept: the row stands on its own and says so
    addn(ifelse(seq_len(nrow(d)) == i, paste0("stated as '", d$relation[i], "' ", substr(d$part_of[i], 1, 60), "; the result it belongs to was not found"), ""))
    d$relation[i] <- ""
  }
}
# do the parts of a total add up? (same unit, relation 'part of', no percentages)
for (pid in unique(d$part_of_result[d$relation == "part of" & nzchar(d$part_of_result)])) {
  k <- which(d$part_of_result == pid & d$relation == "part of" & d$unit_std != "%")
  p <- match(pid, d$result_id)
  tot <- suppressWarnings(as.numeric(d$value[p])); s <- sum(suppressWarnings(as.numeric(d$value[k])), na.rm = TRUE)
  if (length(k) >= 2 && !is.na(tot) && tot > 0 && all(d$unit_std[k] == d$unit_std[p]) && abs(s - tot) > 0.01 * tot)
    addn(ifelse(seq_len(nrow(d)) == p, paste0("its ", length(k), " parts add up to ", format(s, big.mark = ",", scientific = FALSE), ", not ", d$value[p]), ""))
}
addn(ifelse(nzchar(d$repeat_note), paste0("also reported: ", d$repeat_note), ""))


# ------------------------------------------------------- location codes ------
REG <- read.xlsx(TEMPLATE_XLSX, sheet = SHEET_LOCATIONS); REG[is.na(REG)] <- ""
norm_loc <- function(x) {
  x <- tolower(iconv(x, "UTF-8", "ASCII//TRANSLIT", sub = " "))
  x <- gsub("\\b(districts?|regions?|provinces?|communes?|count(y|ies)|sub-?count(y|ies)|villages?|towns?|cities|city|watersheds?|departments?|the|of)\\b", " ", x)
  trimws(gsub("[^a-z0-9]+", " ", x))
}
REG$norm <- norm_loc(REG$location_name)
PREV <- local({ f <- file.path(VOCAB_DIR, "proposed_new_locations.csv"); x <- rd(f)
  if (is.null(x)) data.frame(location_name = character(0), location_id = character(0), stringsAsFactors = FALSE) else x })
LOC_TYPE <- function(level) {
  l <- tolower(level)
  if (!nzchar(l)) return("")
  if (grepl("country|national", l)) return("country")
  if (grepl("region|province|state|governorate", l)) return("region/province")
  if (grepl("district|department|county|prefecture|woreda|zone|cercle", l) && !grepl("sub-?county", l)) return("district/department")
  if (grepl("commune|sub-?county|municipal|kebele|ward|sector|chiefdom|collectivit|\\bct\\b", l)) return("commune/sub-county")
  if (grepl("city|town", l)) return("city/town")
  if (grepl("village|community|ksar|locality|hamlet", l)) return("village")
  if (grepl("site|farm|school|scheme|perimeter|centre|center|landing", l)) return("site (farm, school, facility)")
  if (grepl("watershed|basin|catchment", l)) return("watershed/river basin")
  if (grepl("forest|protected|park|reserve", l)) return("protected area/forest")
  if (grepl("lake|river|valley|wetland|delta|coast|island|mangrove|oasis", l)) return("other natural feature")
  "other"
}
loc_attr <- function(doc, name, field) {
  if (is.null(locs)) return("")
  m <- locs[locs$document == doc & norm_loc(locs$location_name) == norm_loc(name), , drop = FALSE]
  if (nrow(m) && field %in% names(m)) m[[field]][1] else ""
}
proposals <- list(); counters <- list()
loc_code <- function(name, pc, doc, ctry) {
  n <- norm_loc(name)
  if (!nzchar(n) || n %in% c("unspecified", "n a")) {
    hit <- REG$location_id[REG$location_name == "Unspecified" & startsWith(REG$location_id, paste0(pc, "."))]
    if (length(hit)) return(hit[1])
    key <- paste(pc, "unspecified")
    if (is.null(proposals[[key]])) proposals[[key]] <<- data.frame(location_name = "Unspecified", location_id = paste0(pc, ".0"),
      location_type = "N/A", location_type_stated = "N/A", coordinate_latitude = "N/A", coordinate_longitude = "N/A",
      coordinate_type = "N/A", location_country = "N/A", admin1 = "", admin2 = "", coordinate_source = "",
      first_seen_project = pc, source_document = doc, stringsAsFactors = FALSE)
    return(paste0(pc, ".0"))
  }
  # project-specific code: an entry of this project with this name
  own <- REG$location_id[REG$norm == n & startsWith(REG$location_id, paste0(pc, "."))]
  if (length(own)) return(own[1])
  key <- paste(pc, n, tolower(ctry))
  if (!is.null(proposals[[key]])) return(proposals[[key]]$location_id)
  prev <- PREV$location_id[norm_loc(PREV$location_name) == n & PREV$location_id != "" & startsWith(PREV$location_id, paste0(pc, "."))]
  if (length(prev)) code <- prev[1] else {
    if (is.null(counters[[pc]])) {
      ex <- c(REG$location_id[startsWith(REG$location_id, paste0(pc, "."))], PREV$location_id[startsWith(PREV$location_id, paste0(pc, "."))])
      ns <- suppressWarnings(as.integer(sub("^.*\\.", "", ex)))
      counters[[pc]] <<- if (length(ns) && any(!is.na(ns))) max(ns, na.rm = TRUE) else 0
    }
    counters[[pc]] <<- counters[[pc]] + 1
    code <- paste0(pc, ".", counters[[pc]])
  }
  # the same place under another project: copy its coordinates and say so
  other <- REG[REG$norm == n & (tolower(REG$location_country) == tolower(ctry) | !nzchar(ctry)) &
               !REG$coordinate_latitude %in% c("", "N/A"), , drop = FALSE]
  lvl <- loc_attr(doc, name, "level_stated")
  proposals[[key]] <<- data.frame(location_name = trimws(name), location_id = code,
    location_type = LOC_TYPE(lvl), location_type_stated = lvl,
    coordinate_latitude = if (nrow(other)) other$coordinate_latitude[1] else "no data",
    coordinate_longitude = if (nrow(other)) other$coordinate_longitude[1] else "no data",
    coordinate_type = if (nrow(other)) other$coordinate_type[1] else "no data",
    location_country = ctry, admin1 = "", admin2 = "",
    coordinate_source = if (nrow(other)) paste0("copied from ", other$location_id[1]) else "",
    first_seen_project = pc, source_document = doc, stringsAsFactors = FALSE)
  code
}
d$location <- ""
for (i in which(nzchar(d$locations))) {
  nms <- trimws(strsplit(d$locations[i], ";")[[1]]); nms <- nms[nzchar(nms)]
  ctry <- trimws(strsplit(d$countries[i], ";")[[1]])[1] %||% ""
  if (is.na(ctry)) ctry <- ""
  codes <- vapply(nms, function(nm) { c2 <- loc_attr(d$document[i], nm, "country"); loc_code(nm, d$project_code[i], d$document[i], if (nzchar(c2)) c2 else ctry) }, character(1))
  d$location[i] <- paste(unique(codes), collapse = "; ")
}
d$country_ISO3 <- vapply(d$countries, function(cs) {
  v <- trimws(strsplit(cs, ";")[[1]]); v <- v[nzchar(v)]
  if (!length(v)) return("")
  iso <- suppressWarnings(countrycode::countrycode(v, "country.name", "iso3c"))
  paste(unique(iso[!is.na(iso) & iso %in% OPT$country_ISO3]), collapse = "; ")
}, character(1), USE.NAMES = FALSE)

# ------------------------------------------------------ coded fields ---------
iv <- d$scope_level == "intervention-level"
sub_txt <- ifelse(iv, paste(d$subsector_stated, "|", d$intervention_stated), "")
cf <- code_field("subsector type", sub_txt, OPT$subsector_type, DEFS$subsector_type, det_subsector)
d$subsector_type <- cf$value; addn(cf$other)
cb <- code_multi("target_beneficiary", d$target_beneficiary_stated, OPT$target_beneficiary, DEFS$target_beneficiary,
                 function(x) { v <- det_target(x); if (nzchar(v)) v else detect_beneficiary(x) })
d$target_beneficiary <- cb$value; addn(cb$other)
cg <- code_multi("GESI_groups", d$GESI_groups, OPT$GESI_groups, DEFS$GESI_groups)
d$GESI_groups_targeted <- ifelse(nzchar(cg$value), cg$value, ifelse(iv & nzchar(d$GESI_stated), "none stated", ""))
ca <- code_field("GESI_approaches", d$GESI_stated, OPT$GESI_approaches, DEFS$GESI_approaches)
d$GESI_approaches <- ifelse(nzchar(ca$value), ca$value, ifelse(iv & nzchar(d$GESI_stated), "none stated", ""))

has_res <- nzchar(d$result_id)
metric_det <- function(t) {
  parts <- strsplit(t, " \\|\\| ")[[1]]; m <- parts[1]; u <- if (length(parts) > 1) parts[2] else ""
  v <- map_people_metric_det(paste(m, u)); if (nzchar(v) && !stated_is_measure(u)) return(v)
  map_metric_det(m, u)
}
met_txt <- ifelse(has_res, paste0(ifelse(nzchar(d$metric_stated), d$metric_stated, d$result_stated), " || ", d$unit_stated), "")
cm <- code_field("result_metric (what a project result counts)", met_txt, OPT$result_metric, DEFS$result_metric, metric_det)
d$result_metric <- cm$value
conflict <- metric_option_conflict(d$result_metric, ifelse(nzchar(d$metric_stated), d$metric_stated, d$result_stated), "")
d$result_metric[conflict & has_res] <- "other"
addn(ifelse(has_res & d$result_metric == "other", paste0("result_metric 'other': ", substr(squash(ifelse(nzchar(d$metric_stated), d$metric_stated, d$result_stated)), 1, 120)), ""))
lvl_txt <- ifelse(has_res, ifelse(has_words(d$result_stated), paste(d$result_stated, "|", d$unit_stated), d$unit_stated), "")
cl <- code_field("result_level", lvl_txt, OPT$result_level, DEFS$result_level, det_level)
d$result_level <- ifelse(has_res & !nzchar(cl$value), "unclear", cl$value)
addn(ifelse(has_res & d$result_level == "unclear", "result level: the wording does not say which stage of the pathway", ""))
meth <- ifelse(has_res, d$methodology_stated, "")
METH_DET <- function(t) {
  k <- tolower(t)
  if (grepl("randomi[sz]ed|\\brct\\b", k)) return("randomized controlled trial")
  if (grepl("comparison group|control group|counterfactual|difference.in.difference|propensity|quasi", k)) return("quasi-experimental (comparison group)")
  if (grepl("baseline.{0,40}(endline|end.line|final) survey|before.and.after", k)) return("before-after / baseline-endline survey")
  if (grepl("remote sensing|satellite|gis|model", k)) return("remote sensing / modelling")
  if (grepl("participatory", k)) return("participatory assessment")
  if (grepl("monitoring|m&e|progress report|results framework|isr|annual report|database", k) && !grepl("interview|survey|focus", k)) return("routine monitoring data")
  if (grepl("interview|focus group|fgd|case stud|field visit", k) && !grepl("survey|monitoring", k)) return("qualitative (interviews, FGDs, case study)")
  ""
}
cmm <- code_field("evidence_methodology", meth, OPT$evidence_methodology, DEFS$evidence_methodology, METH_DET)
d$evidence_methodology <- ifelse(has_res, ifelse(nzchar(cmm$value), cmm$value, "unclear/not stated"), "")

# direction of change: the figures decide when there is a baseline; a count
# delivered is a positive change; a failed indicator at zero is no change
BAD_METRIC <- "loss|losses|incidence|prevalence|mortality|death|emission|poverty|cost|time to|distance|erosion|degrad|malnutrition|stunting|conflict"
num <- function(x) suppressWarnings(as.numeric(gsub("[^0-9.\\-]", "", x)))
d$result_direction <- ""
for (i in which(has_res)) {
  v <- num(d$value[i]); b <- num(d$baseline[i])
  bad <- grepl(BAD_METRIC, tolower(paste(d$metric_stated[i], d$result_stated[i], d$result_metric[i])))
  dir <- if (!is.na(v) && !is.na(b) && nzchar(d$baseline[i])) {
    if (v == b) "no change" else if ((v > b) != bad) "positive" else "negative"
  } else if (!is.na(v) && v == 0 && grepl("not achieved", tolower(d$status[i]))) "no change"
  else if (!is.na(v) && v > 0 && !bad && (d$category[i] %in% c("reach_people", "physical_quantity", "institutional") ||
           d$result_level[i] %in% c("output", "process"))) "positive"
  else if (grepl("\\b(increase|increased|improv|rose|higher|gain)", tolower(d$result_stated[i])) && !bad) "positive"
  else if (grepl("\\b(decrease|decreased|declin|fell|lower|reduc)", tolower(d$result_stated[i])) && bad) "positive"
  else "unclear"
  d$result_direction[i] <- dir
}
DISAG <- c("sex" = "women|female|\\bmen\\b|\\bmale|girls|boys|femmes|hommes", "age" = "youth|young|children|elderly|\\bage\\b|jeunes|years old",
  "disability" = "disab|handicap", "ethnicity/indigenous status" = "indigenous|ethnic", "income/wealth" = "poor|income|wealth|quintile",
  "livelihood group (e.g., pastoralists, fishers)" = "pastoral|fisher|herder|farmers?:", "location (e.g., rural/urban)" = "rural|urban|region|district|province|county|village")
d$disaggregation <- ifelse(has_res, vapply(d$disaggregated, function(t) {
  if (!nzchar(t)) return("none")
  hit <- names(DISAG)[vapply(DISAG, function(rx) grepl(rx, tolower(t)), logical(1))]
  # readme: disaggregation is the SOCIAL dimension. A breakdown by crop, type
  # of works or delivery channel is not one: it goes to result_notes (17 Nov 2026)
  if (length(hit)) paste(hit, collapse = "; ") else "none"
}, character(1), USE.NAMES = FALSE), "")
nonsocial <- has_res & nzchar(d$disaggregated) & d$disaggregation == "none"
d$disaggregated_values <- ifelse(nonsocial, "", vapply(d$disaggregated, clean_group_values, character(1), USE.NAMES = FALSE))
d$result_value <- d$value
d$result_value_estimated <- ifelse(!nzchar(d$value), "", ifelse(nzchar(d$value_qualifier), "yes", "no"))
d$result_unit <- d$unit_stated
# plain numbers only: a yes/no baseline or target is not a number (readme: numeric fields)
.yn <- function(x) ifelse(grepl("^\\s*(y|n|yes|no|oui|non|true|false)\\s*$", tolower(x)), "", x)
d$baseline_value <- .yn(d$baseline); d$target_value <- .yn(d$target); d$result_year <- d$year
d$result_unit_standard <- ifelse(has_res & nzchar(d$value), d$unit_std, "")
# A result with no year of its own, in a completed project, takes the project
# closing year, and the row says so (17 Nov 2026: four pilot projects had the
# year empty and four had it filled; the rule is now the same everywhere).
g_status <- setNames(as.character(gen$project_status), gen$project_code)
g_close  <- setNames(as.character(gen$closure_year), gen$project_code)
yr_fb <- has_res & !nzchar(d$result_year) & (g_status[d$project_code] %in% "completed") &
         grepl("^(19|20)[0-9]{2}$", ifelse(is.na(g_close[d$project_code]), "", g_close[d$project_code]))
d$result_year[yr_fb] <- g_close[d$project_code[yr_fb]]
d$evidence_methodology_stated <- d$methodology_stated
d$evidence_source <- d$evidence_source_stated
d$result_notes <- squash(paste(
  ifelse(nzchar(d$scope), paste0("scope: ", d$scope), ""),
  ifelse(nonsocial, paste0("| breakdown (not a social disaggregation): ", d$disaggregated), ""),
  ifelse(yr_fb, "| result year: not stated for this result; the project closing year is entered", "")))
d$result_notes <- sub("^\\| ", "", d$result_notes)
pg <- function(x) ifelse(nzchar(x) & x != "0", paste0("PDF p. ", x), "")
d$intervention_pages <- pg(d$intervention_page)
d$GESI_pages <- pg(d$GESI_page)
d$result_pages <- ifelse(has_res, pg(d$page), "")
tt <- function(chk, has) ifelse(!has, "", ifelse(grepl("^verified", chk), "quoted", "paraphrased"))
d$intervention_text_type <- tt(d$intervention_check, nzchar(d$intervention_stated))
d$result_text_type <- tt(ifelse(d$result_stated == d$result_quote, d$quote_check, ""), nzchar(d$result_stated))
d$GESI_intervention <- d$GESI_stated

# ------------------------------------------- project-level, source, QA -------
d$project_title <- gen$project_title[d$proj]
d$project_lead <- gen$project_lead[d$proj]
d$resource_id <- vapply(d$document, docinfo, character(1), "resource_id", USE.NAMES = FALSE)
d$resource_link <- vapply(d$document, docinfo, character(1), "reference_link_1", USE.NAMES = FALSE)
d$evidence_depth <- ifelse(has_res, "2", ifelse(nzchar(d$intervention_stated), "1", "0"))
d$extractor <- paste0("AI (", MODEL, ")"); d$extraction_date <- format(Sys.Date()); d$qa_status <- "not reviewed"
# template conventions for missing values on intervention rows
for (fld in c("subsector_stated", "intervention_stated", "rationale_climate", "rationale_nonclimate", "rationale_stated",
              "GESI_intervention")) d[[fld]][iv & !nzchar(d[[fld]])] <- NR
for (fld in c("subsector_type", "target_beneficiary", "location", "country_ISO3")) d[[fld]][iv & !nzchar(d[[fld]])] <- NR
d$notes <- notes

# evidence beside the values
src <- function(q, p, chk = "") {
  q <- squash(q); s <- ifelse(nzchar(q), paste0("\"", substr(q, 1, 400), "\"", ifelse(nzchar(p) & p != "0", paste0(" (PDF p. ", p, ")"), "")), "")
  ifelse(nzchar(chk) & nzchar(s), paste0(s, " [", chk, "]"), s)
}
d$location_source <- ifelse(nzchar(d$locations), paste0("places as named: ", d$locations), "")
d$intervention_stated_source <- src(ifelse(nzchar(d$intervention_quote), d$intervention_quote, d$intervention_stated), d$intervention_page, d$intervention_check)
d$rationale_source <- ifelse(iv, src(squash(paste(d$rationale_climate, d$rationale_nonclimate, d$rationale_stated)), d$rationale_page, d$rationale_check), "")
d$rationale_source[d$rationale_source == "\"not reported not reported not reported\""] <- ""
d$target_beneficiary_source <- src(d$target_beneficiary_stated, d$target_beneficiary_page)
d$GESI_source <- src(d$GESI_stated, d$GESI_page)
d$result_source <- src(ifelse(nzchar(d$result_quote), d$result_quote, d$result_stated), d$page,
                       ifelse(nzchar(d$value_check), paste0("value ", d$value_check, ifelse(nzchar(d$quote_check), paste0(", quote ", d$quote_check), "")), d$quote_check))
d$baseline_target_source <- ifelse(nzchar(d$baseline) | nzchar(d$target), paste0("baseline ", d$baseline, ", target ", d$target, " as read beside the value (PDF p. ", d$page, ")"), "")

TEMPLATE_COLS <- c("intervention_id", "project_code", "project_title", "project_lead", "location",
  "country_ISO3", "subsector_stated", "subsector_type", "intervention_stated", "intervention_pages",
  "intervention_text_type", "rationale_climate", "rationale_nonclimate", "rationale_stated",
  "target_beneficiary", "GESI_groups_targeted", "GESI_approaches", "GESI_intervention", "GESI_pages",
  "result_id", "result_scope", "result_seq", "result_stated", "result_metric", "result_value",
  "result_value_estimated", "result_unit", "baseline_value", "target_value", "result_year",
  "result_level", "result_direction", "disaggregation", "disaggregated_values",
  "evidence_methodology", "evidence_methodology_stated", "evidence_source", "result_pages",
  "result_text_type", "result_notes", "resource_id", "evidence_depth", "resource_link", "notes",
  "extractor", "extraction_date", "qa_status")
stopifnot(length(TEMPLATE_COLS) == 47)
# not in the template yet: the links between results and the standard unit
LINK_COLS <- c("part_of_result", "relation", "result_unit_standard")
SOURCE_COLS <- c("location_source", "intervention_stated_source", "rationale_source", "target_beneficiary_source",
                 "GESI_source", "result_source", "baseline_target_source")
DIAG <- c("document", "scope_level", "locations", "countries", "metric_stated", "unit_stated", "value_type", "category",
          "status", "indicator_level", "component", "value_check", "quote_check", "intervention_check", "rationale_check",
          "intervention_no", "result_no", "row_flags")
for (cc in c(TEMPLATE_COLS, LINK_COLS, SOURCE_COLS, DIAG)) if (!cc %in% names(d)) d[[cc]] <- ""
out <- d[, c(TEMPLATE_COLS, LINK_COLS, SOURCE_COLS, DIAG)]
out$harmonize_version <- HARM_VERSION

stamp <- paste0(MODEL_TAG, "_", format(Sys.time(), "%Y%m%d_%H%M"))
dir.create(INT_DIR, recursive = TRUE, showWarnings = FALSE)
f <- file.path(INT_DIR, paste0("interventions_harmonized_", stamp, ".csv"))
write_csv(out, f, na = "")
cat("\nwritten:", f, "(", nrow(out), "rows,", length(unique(out$intervention_id[out$intervention_id != "project-level"])),
    "interventions,", sum(nzchar(out$result_id)), "results )\n")
# ------------------------------ location_count of the general sheet ------
# Decision of 17 Nov 2026 (Lolita): location_count is filled from THIS sheet,
# so the count and the coded locations cannot contradict each other. Only the
# lowest level counts: the places that carry at least one result, taken at the
# finest tier present (local places; else large areas such as regions or
# basins). The country code and the larger areas around the counted places are
# coded but not counted. When the document names no place below the country,
# the number it states is kept (41 kebeles, not named) and the notes say so;
# with no number either, the count stays empty (readme: blank if not stated).
loc_types <- c(setNames(REG$location_type, REG$location_id),
               if (length(proposals)) { pp <- do.call(rbind, unname(proposals)); setNames(pp$location_type, pp$location_id) },
               if (nrow(PREV) && "location_type" %in% names(PREV)) setNames(PREV$location_type, PREV$location_id))
loc_tier <- function(t) ifelse(t == "country", 0L,
  ifelse(t %in% c("region/province", "watershed/river basin", "agro-ecological zone", "protected area/forest", "other natural feature"), 1L,
  ifelse(t %in% c("district/department", "commune/sub-county", "city/town", "village", "site (farm, school, facility)",
                  "irrigation scheme/perimeter", "sub-commune unit", "chiefdom/traditional authority area"), 2L, NA_integer_)))
if (!"location_count_model" %in% names(gen)) gen$location_count_model <- gen$location_count
for (cn in c("location_count_estimated", "location_notes", "location_count_source")) if (!cn %in% names(gen)) gen[[cn]] <- ""
for (gi in seq_len(nrow(gen))) {
  pc <- gen$project_code[gi]
  k <- which(d$project_code == pc & has_res & nzchar(d$location))
  codes <- unique(unlist(strsplit(d$location[k], "\\s*;\\s*")))
  codes <- codes[nzchar(codes)]
  ty <- unname(loc_types[codes]); ty[is.na(ty)] <- ""
  tr <- loc_tier(ty)
  kinds <- function(sel) { tb <- table(ty[sel]); paste(sprintf("%d %s", as.integer(tb), names(tb)), collapse = ", ") }
  model_n <- suppressWarnings(as.integer(gen$location_count_model[gi]))
  if (any(!is.na(tr) & tr >= 1)) {
    top <- max(tr, na.rm = TRUE); sel <- !is.na(tr) & tr == top
    gen$location_count[gi] <- as.character(sum(sel))
    lead <- paste0("Location count: ", sum(sel), ", the lowest level coded with a result (", kinds(sel), ").",
                   if (any(!sel)) paste0(" Coded but not counted: ", kinds(!sel), ".") else "",
                   if (!is.na(model_n) && model_n != sum(sel)) paste0(" The document itself gives ", model_n, ".") else "")
    gen$location_count_source[gi] <- "computed from the intervention sheet: lowest-level location codes with at least one result"
    if (!nzchar(gen$location_count_estimated[gi])) gen$location_count_estimated[gi] <- "no"
  } else if (!is.na(model_n) && model_n > 1) {
    gen$location_count[gi] <- as.character(model_n)
    lead <- paste0("Location count: ", model_n, ", the number the document states; the places are not named, so only the country is coded on the intervention sheet.")
  } else {
    gen$location_count[gi] <- ""; gen$location_count_estimated[gi] <- ""
    lead <- "Location count: left empty. The document names no place below the country and states no number of locations."
  }
  gen$location_notes[gi] <- paste0(lead, " || ", sub("^Location count:.*? \\|\\| ", "", gen$location_notes[gi]))
}
write_csv(gen, GEN_CSV, na = "")
cat("general sheet updated with location_count from this sheet:", GEN_CSV, "\n")
cat("results that stand on their own:", sum(nzchar(out$result_id) & !nzchar(out$relation)),
    "| linked rows:", sum(nzchar(out$relation)), "\n")

if (length(proposals) && !DRY) {
  prop <- do.call(rbind, unname(proposals))
  PROP_CSV <- file.path(VOCAB_DIR, "proposed_new_locations.csv")
  old <- rd(PROP_CSV)
  if (!is.null(old)) {
    for (cn in setdiff(names(prop), names(old))) old[[cn]] <- ""
    for (cn in setdiff(names(old), names(prop))) prop[[cn]] <- ""
    key <- function(x) tolower(paste(x$location_name, x$location_country, x$first_seen_project))
    prop <- rbind(old, prop[!key(prop) %in% key(old), names(old), drop = FALSE])
  }
  write.csv(prop, PROP_CSV, row.names = FALSE)
  cat("proposed new locations:", length(proposals), "->", PROP_CSV, "\n")
}

# ---- the lists to review, beside the run (17 Nov 2026) ------------------------
# The working copies stay in catalogues/, where the pipeline reads them; these
# are copies for the person reviewing the run, so everything is in one place.
local({
  rv <- file.path(OUT_DIR, "lists_for_review")
  dir.create(rv, recursive = TRUE, showWarnings = FALSE)
  src <- c(file.path(VOCAB_DIR, "proposed_new_locations.csv"), file.path(REPO, "catalogues", "vocab_decisions.csv"),
           file.path(OUT_DIR, "proposed_new_actors.csv"), file.path(VOCAB_DIR, "proposed_new_actors.csv"))
  src <- src[file.exists(src)]
  ok <- file.copy(src, rv, overwrite = TRUE)
  cat("lists for review:", sum(ok), "file(s) copied to", rv, "\n")
})

# The API's own token counts for this session, so the cost of a run is measured
# and not estimated (17 Nov 2026). catalogues/run_costs.csv is filled from these.
local({
  tu <- tryCatch(ellmer::token_usage(), error = function(e) NULL)
  if (is.data.frame(tu) && nrow(tu)) {
    uf <- file.path(INT_DIR, paste0("token_usage_harmonize_interventions_", format(Sys.time(), "%Y%m%d_%H%M"), ".csv"))
    utils::write.csv(tu, uf, row.names = FALSE)
    cat("token usage:", uf, "\n")
  }
})
