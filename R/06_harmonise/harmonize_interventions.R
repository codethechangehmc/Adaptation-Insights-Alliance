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

MODEL <- Sys.getenv("HARMONIZE_MODEL", Sys.getenv("EXTRACT_MODEL", "gpt-6.1-terra"))
REASONING_EFFORT <- Sys.getenv("REASONING_EFFORT", "medium")   # set in every call (9 Dec 2026): gpt-5-mini and gpt-5 were retired on 11 Dec 2026, and newer models do not all default to medium
MODEL_TAG <- gsub("[^a-z0-9]+", "-", tolower(MODEL))
HARM_VERSION <- "int-s2-v2.21"   # v2.21 (25 Nov 2026, Lolita: "I want quote only"): narrative fields and source quotes are the document's words (00_shared/quote_gate.R); intervention_stated and result_stated are the model's checked quotes, not sentences built from them; the rationale source quotes each printed passage with its page. v2.20 (24 Nov 2026, study of places on the 12 test projects; built on v2.18, the version of run 18; v2.19 was the run 19 version, not adopted): place names checked by 00_shared/place_rules.R (lists split, the country under another form, the whole country in words, places of a plan or proposal, level words, phrases, organisations); a place named only inside an organisation's name also when the organisation word follows it; the type of a place read from its name or the register, else 'not stated in the document'; two spellings of one place in a project share one code; a stated count printed with its figure in brackets ('Five (5) regions') is read; a count that rests on one place of a lower level is flagged; the proposals file keeps the latest coding of a place. v2.18 (20 Nov 2026, review of run 18): the cited page is the page that prints the quote; two rows with the same quote and the value printed once are one; arithmetic adds counts of the same thing only; a metric must fit the unit of its figure; mid-term interventions left with no result are not written. v2.17 (20 Nov 2026): a result is moved to the empty intervention its quote names (run 17: six empty interventions); figures of the project's own management (work plan, monitoring plan, reports, disbursement) are set aside. v2.16 (20 Nov 2026, after the reviews of test runs 16 and 17 without the gold; run 17 re-coded as run17c): a count whose unit is only a kind of place is set aside; a unit of "Number" takes what the indicator counts; an other measure in the same unit (people, organisations) is two results; a metric is never empty; the location note no longer calls the main pass count a number of the document. From run 16: a GEF table quote that prints its own column headings decides baseline and target ("Expected at PIF" is a target); a figure achieved with another funder's money is set aside, the paragraph before the quote read on the cited page or either side; applications or applicants to a call are not results; two figures more than five times apart are not two values of one result; a value of the results table is routine monitoring data when no other method is stated. v2.15 (20 Nov 2026, after the review of test run 14b against the documents): baseline and target kept only when printed in that role; not-achieved figures (future, capacity, before the project, scope of a plan) excluded; indirect beneficiaries and parts by sex; results moved to the places their quote names (readme step 5); figures credited to another funder flagged. v2.14 (19 Nov 2026, after test run 15): names that are not places (descriptions, organisations of the actor register, places named only inside an organisation name) go to the notes; spellings with the words in another order are one place; an untyped name takes the type of the same place spelled another way. v2.13 (19 Nov 2026, decision of Lolita): a place named only as an end of a road, track or canal goes to the notes and is not coded. v2.12 (19 Nov 2026, decision of Lolita on Zambia): a stated number of places larger than the number named is the count; the named places go in the notes. v2.11 (19 Nov 2026, decision of Lolita): location_count follows the readme, every place where an intervention was implemented, with or without a result; short place names are quoted as whole words. v2.10 (19 Nov 2026, after test run 14): faithfulness counts the indicator label as source and a qualifier only before a figure; "results table" only for table rows; a bare % unit is completed from the statement. v2.9 (19 Nov 2026): a statement may not say more than its quote (figures, change or cause, qualifiers); otherwise it is built from the checked fields. v2.8 (19 Nov 2026): result_stated is the extraction's one-sentence statement, or for a table row a sentence built from its fields; unreadable statements are flagged for the reviewer. v2.7 (19 Nov 2026): quotes for places from the full PDF page text, apostrophes and hyphens tolerated, web addresses never quoted. v2.6 (19 Nov 2026): result_stated says what the figure is when its quote is a long passage; small lists printed in one passage are linked by arithmetic. v2.5 (19 Nov 2026): source columns are quotes (rule of Lolita): each place with the sentence that names it, the baseline and target with the sentence that prints them. v2.4 (18 Nov 2026): people first also when the other figure is a work or an area (75 households served by 60 ha: the households are the result). v2.3 (18 Nov 2026, after test run 8 on four unseen documents): a line of a long annex list under a printed total is not a result row; people first (the people reached are the result, the sessions the other measure); location_count counts untyped named places and forests or parks as sites, leaves out places that are only the subject of a study or plan, keeps a number stated for a finer level than the places named, and counts a place once under two spellings. v2.2 (18 Nov 2026): links arrive by row number from the reading step (nar-v2.0) and a second value as a note; figures that add up to a result of the same unit, on the same page or the next, are linked as its parts (in the gold standard the parts add up to their total in 30 of 36 cases). v2.1 (18 Nov 2026): consolidation step. All the rows of a project are put to the model together and it organises them by row number (result, part of, other measure of, same result as, second value of, not a result); the acceptance checks then verify every link. Before it, 101 of the 195 gold linked rows the run found stood alone and 46 were attached to the wrong result. v2.0 (18 Nov 2026): acceptance checks. Every row and every link is checked before it is written: exclusions the model ignores are applied in code; a link needs units that agree and a part smaller than its total, people are never part of a count of works; a second value of a result goes to the notes of the row that stands (the results table wins: decision of Lolita, 18 Nov 2026); a repeat inside one document is merged on value and unit; a quality report is written with every run. v1.6 (18 Nov 2026): a result has a number (hard rule set by Lolita). A row with no numeric value is not written: in test run 5c the passes returned 63 such rows, 7 of them in the gold standard. v1.5 (17 Nov 2026, late): a value must be printed in its own quote; a row whose value is not there (computed, mistyped, taken from another passage) is set aside for review. v1.4 (17 Nov 2026, after test run 3): in a project with a final document, a mid-term value is kept only as the earlier value of ONE final result (matched on wording, one to one); a mid-term figure with no final counterpart goes to a review list and is not written as a result (Morocco gave 68 mid-term rows, most unlinked or linked to the wrong result). A statement without a number that only names the project's own report, poster, press coverage, study tour or office equipment is not a result. v1.3 (17 Nov 2026, after test run 2): results without a number are merged when they read alike, and one whose quote is not on the page is dropped. v1.2 (17 Nov 2026, after the pilot v2 test run): one result, one row (results assigned by the intervention pass are read once, repeats inside a project are merged, mid-term values are kept as earlier values); links between results (part_of_result, relation); result_unit_standard; yes/no baselines and targets emptied; group values in one form; the lists to review are copied into the run folder. v1.1 (17 Nov 2026, pilot v2 review): location_count of the general sheet computed here from the coded locations that carry a result (lowest level only); result year falls back to the closing year, flagged; disaggregation is social only. v1.0 (16 Nov 2026): intervention-specific sheet of the 11 Nov template; previous history (loc-s2-v1.x) under harmonize_locations.R
DRY <- nzchar(Sys.getenv("HARMONIZE_DRY"))
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"),
              file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(p)) { readRenviron(p); break }

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
source(file.path(REPO, "R", "00_shared", "paths.R"))
source(file.path(REPO, "R", "00_shared", "llm_retry.R"))      # llm_try(): a failed call is tried again (19 Nov 2026)
source(file.path(REPO, "R", "00_shared", "result_checks.R"))  # int-s2-v2.15: baseline/target roles, not achieved, metric rules, other funders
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
res_all <- res
cat("intervention rows:", S1_ROWS, "\nlocations:        ", S1_LOCS, "\ngeneral sheet:    ", GEN_CSV,
    "\nproject results:  ", if (is.null(res)) "(none found)" else S1_RES, if (DRY) "\n(dry: rules and decision cache only)", "\n")

source(file.path(REPO, "R", "00_shared", "clean_fields.R"))
source(file.path(REPO, "R", "00_shared", "narrative_candidates.R"))
source(file.path(REPO, "R", "00_shared", "narrative_blocks.R"))     # arith_parts()

.n_replaced <- 0L
.nums_of <- function(x) { m <- regmatches(x, gregexpr("[0-9][0-9,]*(\\.[0-9]+)?", x))[[1]]; unique(sub("\\.0+$", "", gsub(",", "", m))) }
.faithful <- function(s, q, value, baseline = "", target = "", year = "", label = "") {
  s <- squash(s); q <- squash(paste(q, label)); why <- character(0)
  if (!nzchar(s) || !nzchar(q)) return("")
  ok <- c(.nums_of(q), .nums_of(paste(value, baseline, target, year)))
  extra <- setdiff(.nums_of(s), ok)
  if (length(extra)) why <- c(why, paste0("figure(s) not in the quote: ", paste(head(extra, 3), collapse = ", ")))
  cw <- "\\b(increas|improv|reduc|decreas|declin|rose|risen|fell|grew|doubl|tripl|due to|thanks to|as a result|led to|because)"
  if (grepl(cw, tolower(s), perl = TRUE) && !grepl(cw, tolower(q), perl = TRUE)) why <- c(why, "states a change or a cause the quote does not")
  qual <- "\\b(about|approximately|around|over|more than|nearly|almost|up to|less than|at least|some|estimated)\\s+(\\(?[0-9])"
  if (grepl(qual, tolower(q), perl = TRUE) && !grepl(sub("\\\\s\\+.*$", "", qual), tolower(s), perl = TRUE)) why <- c(why, "drops the qualifier of the quote")
  paste(why, collapse = "; ")
}
.short_stmt <- function(quote, what, value, unit, statement = "", level = "", baseline = "", target = "", year = "") {
  q <- squash(quote); w <- squash(what); s <- squash(statement)
  # the model's sentence, when it carries the value and reads on its own
  if (nzchar(s) && isTRUE(value_in_quote(value, s)) && !grepl("^(Of these|These|This|It|They|The same|Of which|Including)\\b", s)) {
    if (!nzchar(.faithful(s, q, value, baseline, target, year, w))) return(s)
    .n_replaced <<- .n_replaced + 1L          # the sentence says more than its quote: built from the checked fields instead
  }
  table_row <- grepl("(\\d[\\d.,]*%?\\s+){3,}", paste0(q, " "), perl = TRUE)
  if (nzchar(w) && (table_row || nchar(q) > 160 || !nzchar(q))) {
    ctx <- c(if (nzchar(year)) paste0("in ", year), if (nzchar(baseline)) paste0("baseline ", baseline), if (nzchar(target)) paste0("target ", target))
    return(paste0(w, ": ", value, if (nzchar(unit)) paste0(" ", unit) else "", if (length(ctx)) paste0(" (", paste(ctx, collapse = ", "), ")") else "",
                  if (table_row) ", results table" else ""))
  }
  if (nzchar(q)) q else w
}
# readability of a statement (tests of 19 Nov 2026); "" when it reads well
.unreadable <- function(s, unit) {
  s <- squash(s); why <- character(0)
  if (grepl("(\\d[\\d.,]*%?\\s+){3,}", paste0(s, " "), perl = TRUE)) why <- c(why, "copies a table row")
  if (grepl("^(Of these|These|This|It |They|The same|Which|Of which|Including|\\(|[a-z])", s, perl = TRUE)) why <- c(why, "starts mid-sentence")
  if (nchar(s) > 220) why <- c(why, "longer than 220 characters")
  if (tolower(trimws(unit)) %in% c("%", "number", "")) why <- c(why, "unit does not say what is counted")
  paste(why, collapse = "; ")
}

source(file.path(REPO, "R", "00_shared", "vocab_cache.R"))
source(file.path(REPO, "R", "00_shared", "loc_rules.R"))
source(file.path(REPO, "R", "00_shared", "place_rules.R"))   # int-s2-v2.20: place names (24 Nov 2026)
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
  chat <- chat_openai(model = MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = paste(
    "You classify grey-literature extraction snippets into a fixed vocabulary.",
    "Choose EXACTLY one value per item, from the list given. If the snippet does",
    "not actually state this field, answer exactly 'NOT STATED'. If it states the",
    "field but no value fits, answer 'OTHER'. Never force a bad fit."))
  prompt <- paste0("VOCABULARY for ", what, ":\n", paste("-", vocab, collapse = "\n"),
    if (nzchar(defs)) paste0("\n\nDEFINITIONS:\n", defs) else "", "\n\nITEMS:\n",
    paste0("[", seq_along(idx), "] ", substr(texts[idx], 1, 300), collapse = "\n"),
    "\n\nReturn one choice per item id.")
  r <- llm_try(function() chat$clone()$chat_structured(prompt, type = type_array(items = type_object(
    idx = type_integer("The item id in brackets."),
    choice = type_string("One vocabulary value verbatim, 'OTHER' or 'NOT STATED'.")))), label = what)
  if (inherits(r, "error")) { warning(what, ": ", conditionMessage(r)); r <- NULL }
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
    rows$result_stated[i] <- .short_stmt(res$result_quote[k], res$metric_stated[k], res$value[k], res$unit_stated[k], if ("statement" %in% names(res)) res$statement[k] else "", res$indicator_level[k], res$baseline[k], res$target[k], res$year[k])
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
    result_stated = vapply(seq_len(nrow(res)), function(z) .short_stmt(res$result_quote[z], res$metric_stated[z], res$value[z], res$unit_stated[z], if ("statement" %in% names(res)) res$statement[z] else "", res$indicator_level[z], res$baseline[z], res$target[z], res$year[z]), character(1)),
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
d$unit_stated <- vapply(seq_len(nrow(d)), function(i) unit_from_label(d$unit_stated[i], paste(d$metric_stated[i], d$result_stated[i])), character(1))
d$unit_std <- vapply(seq_len(nrow(d)), function(i) unit_standard(d$unit_stated[i], d$value[i]), character(1))
d$repeat_note <- ""; d$link_key <- NA_integer_
# links and notes carried by row number from the reading step (nar-v2.0): the
# row says which row of session1_results it belongs to, no wording is matched
d$also_gives <- ""
if (!is.null(res_all) && nrow(res_all) && "link_no" %in% names(res_all)) local({
  ra <- res_all; ra[is.na(ra)] <- ""
  s1no <- ifelse(grepl("^s", d$result_no), sub("^s", "", d$result_no), ifelse(d$scope_level == "project-level", d$result_no, ""))
  k <- match(paste(d$document, s1no), paste(ra$document, ra$result_no_doc)); k[!nzchar(s1no)] <- NA
  ln <- ifelse(is.na(k), "", ra$link_no[k])
  if ("also_gives" %in% names(ra)) d$also_gives <<- ifelse(is.na(k), "", ra$also_gives[k])
  n <- 0
  for (i in which(nzchar(ln))) { tg <- which(d$document == d$document[i] & s1no == ln[i]); if (length(tg)) { d$link_key[i] <<- d$rowkey[tg[1]]; n <- n + 1 } }
  cat("  links carried by row number from the reading step: ", n, "\n", sep = "")
})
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
      # int-s2-v2.18 (run 18, Ethiopia: "Ha of agriculture land 827.00" in two rows with two metrics): the same quote
      # on the same page, printing the value once, is the same figure whatever the rows call it
      sameq <- samepage && nzchar(d$result_quote[i]) && identical(tolower(squash(d$result_quote[i])), tolower(squash(d$result_quote[j]))) &&
        sum(.rc_same(rc_numbers(d$result_quote[i], rc_is_table_row(d$result_quote[i]))$num, .vnum[i])) == 1
      if (sm < need && !sameq) next
      .drop[j] <- TRUE
      d$link_key[!is.na(d$link_key) & d$link_key == d$rowkey[j]] <- d$rowkey[i]
      if (!nzchar(d$also_gives[i]) && nzchar(d$also_gives[j])) d$also_gives[i] <- d$also_gives[j]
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
# A result has a number (hard rule, Lolita, 18 Nov 2026). An achievement stated
# without a figure is not a result and is not written, whatever pass returned
# it. The intervention it was attached to keeps its row (next block).
.no_number <- which(!.drop & !nzchar(trimws(d$value)) & nzchar(trimws(d$result_stated)))
.no_number <- c(.no_number, which(!.drop & nzchar(trimws(d$value)) & is.na(.vnum)))
.drop[.no_number] <- TRUE
cat("  a result has a number: ", length(.no_number), " row(s) without a numeric value not written\n", sep = "")
# the text of a document page, read once (int-s2-v2.15; moved here in v2.16 so the exclusions can read it)
.PGT <- list()
.page_text <- function(doc, pg, raw = FALSE) {
  pg <- suppressWarnings(as.integer(pg)); if (!nzchar(doc) || is.na(pg)) return("")
  if (is.null(.PGT[[doc]])) {
    led <- tryCatch(read.csv(file.path(GL_ROOT, "04_Screening", "scope_screen.csv"), stringsAsFactors = FALSE, fileEncoding = "UTF-8-BOM"), error = function(e) NULL)
    path <- ""; if (!is.null(led)) { k <- which(tolower(led$filename) == tolower(basename(doc))); if (length(k)) path <- file.path(DOCS_ROOT, led$folder[k[1]], led$filename[k[1]]) }
    .PGT[[doc]] <<- if (nzchar(path) && file.exists(path)) tryCatch(suppressMessages(pdftools::pdf_text(path)), error = function(e) character(0)) else character(0)
  }
  x <- .PGT[[doc]]; y <- if (pg >= 1 && pg <= length(x)) x[pg] else ""
  if (raw) y else squash(y)
}
# int-s2-v2.16: the text of the paragraph before a quote, looked for on the cited page and the pages either side
# (run 16: the NORAD sentence was on the page before the one the rows cited)
.ctx_before <- function(doc, pg, quote, n = 500) {
  q <- substr(squash(quote), 1, 40); pg <- suppressWarnings(as.integer(pg))
  if (!nzchar(q) || is.na(pg)) return("")
  for (p in c(pg, pg - 1L, pg + 1L)) {
    raw <- .page_text(doc, p, raw = TRUE); if (!nzchar(raw)) next
    x <- squash(gsub("\n[ \t]*\n", " ¶ ", raw))
    k <- regexpr(q, x, fixed = TRUE)
    if (k > 0) return(trimws(sub(".*¶", "", substr(x, max(1, k - n), k - 1))))
  }
  ""
}
.own_org <- setNames(apply(gen[, intersect(c("project_title", "project_lead_name", "project_lead_source", "funder_source", "implementor_source"), names(gen)), drop = FALSE], 1, paste, collapse = " "), gen$project_code)
# exclusions the model does not apply reliably (int-s2-v2.0)
.ruleout <- integer(0); .rulewhy <- character(0)
for (i in which(!.drop & nzchar(d$value))) {
  w <- not_result_by_rule(d$value[i], d$unit_std[i], c(d$result_stated[i], d$result_quote[i], d$metric_stated[i]))
  if (!nzchar(w)) w <- rc_not_achieved(d$value[i], d$result_quote[i], d$result_stated[i])   # int-s2-v2.15
  if (!nzchar(w)) w <- rc_process_count(d$unit_stated[i], d$metric_stated[i], d$result_quote[i], d$value[i])   # int-s2-v2.16: applications to a call
  if (!nzchar(w)) w <- rc_place_count(d$unit_stated[i], d$metric_stated[i], d$result_stated[i])                 # int-s2-v2.16: a count of places
  if (!nzchar(w)) w <- rc_management(d$metric_stated[i], d$result_stated[i])                                     # int-s2-v2.17: the project's own management
  if (!nzchar(w) && nzchar(d$result_quote[i]))   # int-s2-v2.16: achieved with another funder's money (run 16: the NORAD activation in Lesotho)
    w <- rc_other_funder(d$result_quote[i], d$value[i], paste(.own_org[gen$project_code[d$proj[i]]], d$intervention_stated[i], rc_source_funder(d$document[i])),
                         .ctx_before(d$document[i], d$page[i], d$result_quote[i]), money_only = TRUE)
  if (nzchar(w)) { .drop[i] <- TRUE; .ruleout <- c(.ruleout, i); .rulewhy <- c(.rulewhy, w) }
}
# int-s2-v2.3: a line of a long annex list printed under a total is not a result row
local({
  bf <- list.files(OUT_DIR, "^narrative_blocks_.*\\.csv$", full.names = TRUE)
  if (!length(bf)) return(invisible())
  B <- do.call(rbind, lapply(bf, function(f) { x <- suppressMessages(readr::read_csv(f, col_types = readr::cols(.default = "c"))); as.data.frame(x[, c("document", "page", "text")]) }))
  B <- B[!duplicated(B), , drop = FALSE]
  key <- function(x) tolower(sub("\\.pdf$", "", basename(x), ignore.case = TRUE))
  n <- 0L
  for (doc in unique(d$document[!.drop])) {
    b <- B[key(B$document) == key(doc), , drop = FALSE]
    if (!nrow(b)) next
    ll <- squash(list_lines_under_total(b$text, b$page))
    if (!length(ll)) next
    for (i in which(d$document == doc & !.drop & nzchar(d$value))) {
      q <- if (nzchar(trimws(d$result_quote[i]))) d$result_quote[i] else d$result_stated[i]
      ql <- trimws(strsplit(q, " // ", fixed = TRUE)[[1]])
      hit <- ql[vapply(ql, function(z) isTRUE(value_in_quote(d$value[i], z)), logical(1))]
      if (length(hit) && all(squash(hit) %in% ll)) {
        .drop[i] <<- TRUE; .ruleout <<- c(.ruleout, i); n <- n + 1L
        .rulewhy <<- c(.rulewhy, "a line of an annex list printed under a total: the total is the result")
      }
    }
  }
  cat("  annex lists under a printed total: ", n, " list line(s) not written as results\n", sep = "")
})
# The same figure twice in one document: the same result stated again, or two
# results that share a value? Wording does not tell (measured on the review of
# test run 5c), so each pair is put to the model with both rows in view. Its
# answers are kept in the decision cache: a second run asks nothing.
pairs_same_result <- local({
  ord <- order(!.is_main, d$scope_level != "intervention-level", !(nzchar(d$baseline) | nzchar(d$target)), seq_len(nrow(d)))
  rank <- integer(nrow(d)); rank[ord] <- seq_along(ord)
  P <- NULL
  for (key in unique(paste(d$proj, d$document)[!.drop & nzchar(d$value) & !is.na(.vnum)])) {
    k <- which(paste(d$proj, d$document) == key & !.drop & nzchar(d$value) & !is.na(.vnum) & .vnum != 0)
    if (length(k) < 2) next
    for (a in seq_along(k)) for (b in seq_along(k)) if (b > a) {
      i <- k[a]; j <- k[b]
      if (abs(.vnum[i] - .vnum[j]) > 1e-9 * max(1, abs(.vnum[i]))) next
      ui <- d$unit_std[i]; uj <- d$unit_std[j]
      if (ui != uj && !(ui %in% c("", "number") || uj %in% c("", "number"))) next
      if (identical(squash(d$result_quote[i]), squash(d$result_quote[j])) && nzchar(d$result_quote[i])) next      # two cells of one line
      if (nzchar(d$part_of[i]) && nzchar(d$part_of[j]) && tolower(d$part_of[i]) != tolower(d$part_of[j])) next
      P <- rbind(P, c(i, j))
    }
  }
  if (is.null(P)) return(integer(0))
  side <- function(i) paste0(d$value[i], if (nzchar(d$unit_stated[i])) paste0(" ", d$unit_stated[i]) else "", " (p. ", d$page[i], "): ",
                             substr(squash(if (nzchar(d$result_quote[i])) d$result_quote[i] else d$result_stated[i]), 1, 118))
  txt <- vapply(seq_len(nrow(P)), function(z) paste0("A = ", side(P[z, 1]), " || B = ", side(P[z, 2])), character(1))
  ans <- llm_choose("same result stated twice (two rows of one document with the same value)", txt, c("same result", "different results"),
    paste("same result = A and B report the SAME achievement of the project: the same thing counted, for the same group, place and period,",
          "printed in two places of the document (a summary and a table, a table and an annex, a sentence and a list).",
          "different results = they count different things, groups, places or indicators that happen to have the same value",
          "(731 pupils and 731 workshop participants; walls at two sites; two indicators of a form). When unsure: different results."))
  gone <- integer(0)
  for (z in which(ans == "same result")) {
    i <- P[z, 1]; j <- P[z, 2]
    if (i %in% gone || j %in% gone) next
    if (rank[j] < rank[i]) { tmp <- i; i <- j; j <- tmp }
    gone <- c(gone, j)
    for (f in c("baseline", "target", "year", "disaggregated", "methodology_stated", "evidence_source_stated"))
      if (!nzchar(d[[f]][i]) && nzchar(d[[f]][j])) d[[f]][i] <<- d[[f]][j]
    d$repeat_note[i] <<- paste(Filter(nzchar, c(d$repeat_note[i], paste0("p. ", d$page[j]))), collapse = "; ")
    # what pointed at the row that goes now points at the row that stays
    d$link_key[!is.na(d$link_key) & d$link_key == d$rowkey[j]] <<- d$rowkey[i]
    same_doc <- d$document == d$document[j] & nzchar(d$part_of) & tolower(squash(d$part_of)) == tolower(squash(d$metric_stated[j]))
    if (nzchar(d$metric_stated[j]) && any(same_doc)) d$part_of[same_doc] <<- d$metric_stated[i]
  }
  cat("  the same figure twice in one document: ", nrow(P), " pair(s) looked at, ", sum(ans == "same result"), " the same result, ",
      sum(!nzchar(ans)), " left open\n", sep = "")
  gone
})
.drop[pairs_same_result] <- TRUE
.QR <- list(no_number = length(.no_number), ruled_out = table(.rulewhy))
.aside_extra <- if (length(.ruleout)) data.frame(reason = paste0("not a result: ", .rulewhy), project = d$proj[.ruleout], document = d$document[.ruleout],
  page = d$page[.ruleout], value = d$value[.ruleout], unit_stated = d$unit_stated[.ruleout], metric_stated = d$metric_stated[.ruleout],
  result_stated = d$result_stated[.ruleout], result_quote = d$result_quote[.ruleout], stringsAsFactors = FALSE) else NULL
cat("  exclusions applied in code: ", length(.ruleout), " row(s)\n", sep = "")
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

# int-s2-v2.17 (run 17): a result goes to the intervention its own quote names. The intervention pass split
# Rwanda's Community Adaptation Fund into five value chains but left their results under the fund, and put
# Djibouti's "300 women (6 NGOs) benefited from materials and equipment" under social transfers, so six
# interventions stood empty. A result is moved to an intervention that has none when its quote and statement share
# more of that intervention's own words (words no other intervention of the document uses) than of its current one's,
# and only one such intervention matches. Each move is noted on the row.
d$check_note <- ""
local({
  ivf <- intersect(c("intervention_no", "intervention_stated", "intervention_quote", "intervention_page", "locations", "countries",
                     "subsector_stated", "rationale_climate", "rationale_nonclimate", "rationale_stated", "rationale_page",
                     "target_beneficiary_stated", "target_beneficiary_page", "GESI_stated", "GESI_groups", "GESI_page",
                     "intervention_check", "rationale_check"), names(d))
  stop_w <- c("project", "projects", "activities", "activity", "support", "supported", "including", "through", "which", "their", "these",
              "those", "other", "under", "within", "between", "about", "funded", "funding", "provided", "provision", "development",
              "developed", "design", "implementation", "implemented", "capacity", "programme", "program", "component", "climate",
              # generic words that matched the wrong intervention on run 17 (business planning -> water planning,
              # improved cook stoves -> improved milk collection, government, local)
              "planning", "improved", "improve", "government", "governments", "local", "national", "management", "services",
              "service", "strengthen", "strengthening", "community", "communities", "households", "farmers", "members",
              "people", "institutions", "systems", "information", "training", "trainings", "technical")
  words <- function(s) { w <- unique(strsplit(tolower(gsub("[^A-Za-z]+", " ", paste(s, collapse = " "))), " ")[[1]]); w[nchar(w) >= 5 & !w %in% stop_w] }
  iv_rows <- which(d$scope_level == "intervention-level")
  moved <- 0L; blank_gone <- integer(0)
  for (doc in unique(d$document[iv_rows])) {
    k <- iv_rows[d$document[iv_rows] == doc]
    ivs <- unique(d$intervention_no[k]); if (length(ivs) < 2) next
    first <- vapply(ivs, function(v) k[d$intervention_no[k] == v][1], integer(1))
    W <- lapply(first, function(r) words(d$intervention_stated[r])); names(W) <- ivs
    own <- lapply(ivs, function(v) setdiff(W[[v]], unlist(W[setdiff(ivs, v)]))); names(own) <- ivs
    empty <- ivs[vapply(ivs, function(v) !any(nzchar(d$value[k[d$intervention_no[k] == v]])), logical(1))]
    if (!length(empty)) next
    for (i in k[nzchar(d$value[k])]) {
      qw <- words(c(d$result_quote[i], d$result_stated[i]))
      cur <- length(intersect(own[[d$intervention_no[i]]], qw))
      sc <- vapply(empty, function(e) length(intersect(own[[e]], qw)), integer(1))
      # the best-matching empty intervention, when it beats both the current one and every other empty one
      best <- max(sc); second <- if (length(sc) > 1) sort(sc, decreasing = TRUE)[2] else 0L
      cand <- if (best > cur && best > second) empty[which(sc == best)] else character(0)
      # a match on one word counts only when the word is in the name of the line of work (its first eight words):
      # 'beekeeping' in "CAF-funded beekeeping activities"; not 'sustainable' deep in an MRV intervention (run 17)
      if (length(cand) == 1 && best == 1) {
        head <- words(paste(head(strsplit(squash(d$intervention_stated[first[[cand]]]), " ")[[1]], 8), collapse = " "))
        if (!length(intersect(intersect(own[[cand]], qw), head))) cand <- character(0)
      }
      if (nzchar(Sys.getenv("DEBUG_MOVE")) && grepl(Sys.getenv("DEBUG_MOVE"), paste(d$result_quote[i], d$result_stated[i]), ignore.case = TRUE)) cat("DEBUG", d$intervention_no[i], "cur", cur, "| empty", paste(empty, sc, collapse = " "), "| q:", substr(d$result_quote[i], 1, 90), "
")
      if (length(cand) != 1) next
      src <- first[[cand]]
      d$check_note[i] <<- squash(paste(d$check_note[i], paste0("| moved to the intervention its quote names (", paste(intersect(own[[cand]], qw), collapse = ", "),
                                                               "); it had been given to: ", substr(d$intervention_stated[i], 1, 60))))
      for (f in ivf) d[[f]][i] <<- d[[f]][src]
      moved <- moved + 1L
    }
  }
  # an intervention that now has results no longer needs its blank row
  for (key in unique(paste(d$document, d$intervention_no)[d$scope_level == "intervention-level"])) {
    k <- which(paste(d$document, d$intervention_no) == key & d$scope_level == "intervention-level")
    if (any(nzchar(d$value[k])) && any(!nzchar(d$value[k]))) blank_gone <- c(blank_gone, k[!nzchar(d$value[k])])
  }
  if (length(blank_gone)) d <<- d[-blank_gone, , drop = FALSE]
  cat("  results moved to the intervention their quote names: ", moved, "\n", sep = "")
})
# int-s2-v2.18 (run 18, Morocco PACCZO: 14 empty rows): in a project with a final document, the mid-term document's
# own description of an intervention that is left with no result is not written. Its figures were kept as earlier
# values of the final ones or set aside; the final document's interventions describe the project.
local({
  dt <- tolower(vapply(d$document, function(x) paste(docinfo(x, "document_type_stated"), x), character(1), USE.NAMES = FALSE))
  mid <- grepl("mid-?term|\\bmtr\\b|interim|mi-parcours|revue . mi", dt)
  has_final <- vapply(d$proj, function(p) any(d$proj == p & !mid), logical(1))
  gone <- which(d$scope_level == "intervention-level" & mid & has_final & !nzchar(d$value))
  if (length(gone)) d <<- d[-gone, , drop = FALSE]
  cat("  mid-term interventions with no result, in a project with a final document: ", length(gone), " row(s) not written\n", sep = "")
})

# int-s2-v2.15 (readme, step 5): a result whose own quote names some of its intervention's places goes to an
# intervention entry for those places; the intervention key below includes the places, so it gets its own id
# (d$check_note is created above, int-s2-v2.17)
.nm_in <- function(nm, q) { a <- iconv(nm, to = "ASCII//TRANSLIT"); b <- iconv(q, to = "ASCII//TRANSLIT")
  !is.na(a) && !is.na(b) && nzchar(a) && grepl(paste0("(?<![A-Za-z0-9])", gsub("([.^$|()\\[\\]{}*+?\\\\])", "\\\\\\1", a, perl = TRUE), "(?![A-Za-z0-9])"), b, perl = TRUE) }
.n_split <- 0L
for (i in which(nzchar(d$value) & nzchar(d$locations) & d$scope_level == "intervention-level")) {
  nms <- trimws(strsplit(d$locations[i], ";")[[1]]); nms <- nms[nzchar(nms)]
  if (length(nms) < 2) next
  hit <- nms[vapply(nms, function(z) .nm_in(z, d$result_quote[i]), logical(1))]
  if (length(hit) && length(hit) < length(nms)) {
    d$check_note[i] <- squash(paste(d$check_note[i], paste0("| places of this result as its quote names them (", paste(hit, collapse = ", "),
                                                           "); the intervention also covers ", paste(setdiff(nms, hit), collapse = ", "), ".")))
    d$locations[i] <- paste(hit, collapse = "; "); .n_split <- .n_split + 1L
  }
}
cat("  results moved to the places their own quote names (readme step 5): ", .n_split, "\n", sep = "")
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
addn(ifelse(nzchar(d$also_gives), d$also_gives, ""))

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
# ---- arithmetic (int-s2-v2.2): figures that add up to a result are its parts ---
# int-s2-v2.18 (run 18, Ethiopia: 5 woredas + 6 woredas + 11 regional focal points were linked as parts of 22 woreda
# focal points): a count in the catch-all unit 'number' adds up only with counts of the same thing, the last noun of
# its unit before of / with / for ... ("woredas with plans" counts woredas, "regional focal points trained" points)
.count_noun <- function(u) {
  u <- sub("\\s+(of|for|in|per|with|from|to|at|under|across|among|by|on|that|which|who)\\s.*$", "", tolower(u %||% ""))
  w <- strsplit(trimws(gsub("[^a-z ]+", " ", u)), "\\s+")[[1]]
  w <- w[nzchar(w) & !(nchar(w) > 5 & grepl("(ed|ing)$", w))]
  if (!length(w)) "" else sub("s$", "", w[length(w)])
}
.arith_unit <- function(k) ifelse(d$unit_std[k] == "number", paste0("number:", vapply(d$unit_stated[k], .count_noun, character(1), USE.NAMES = FALSE)), d$unit_std[k])
local({
  n <- 0
  for (key in unique(paste(d$project_code, d$document))) {
    k <- which(paste(d$project_code, d$document) == key & nzchar(d$result_id))
    if (length(k) < 3) next
    free <- !nzchar(d$relation[k])
    par <- arith_parts(d$value[k], .arith_unit(k), d$page[k], can_be_total = free, can_be_part = free)
    for (z in which(!is.na(par))) {
      i <- k[z]; d$relation[i] <<- "part of"; d$part_of_result[i] <<- d$result_id[k[par[z]]]; n <- n + 1
      addn(ifelse(seq_len(nrow(d)) == i, "linked by arithmetic: with the other parts it adds up to the total", ""))
    }
  }
  cat("  arithmetic: ", n, " row(s) linked as parts because they add up to a result of the same unit\n", sep = "")
  # int-s2-v2.6: small lists printed in one passage (4 + 3 + 2 + 1 = 10 SMEs)
  n2 <- 0L
  for (key in unique(paste(d$project_code, d$document, d$page))) {
    k <- which(paste(d$project_code, d$document, d$page) == key & nzchar(d$result_id) & !nzchar(d$relation) & nzchar(d$value))
    if (length(k) < 3) next
    qk <- substr(squash(d$result_quote[k]), 1, 80); shared <- nzchar(qk) & (duplicated(qk) | duplicated(qk, fromLast = TRUE))   # the same passage: same opening words
    if (sum(shared) < 2) next
    par <- arith_parts(d$value[k], .arith_unit(k), d$page[k], can_be_total = rep(TRUE, length(k)), can_be_part = shared, min_total = 2)
    for (z in which(!is.na(par))) {
      i <- k[z]; tg <- k[par[z]]
      if (nzchar(d$relation[i])) next
      d$relation[i] <<- "part of"; d$part_of_result[i] <<- d$result_id[tg]; n2 <- n2 + 1L
      addn(ifelse(seq_len(nrow(d)) == i, "linked by arithmetic: a figure of a list printed in one passage, with the others it adds up to the total", ""))
    }
  }
  cat("  arithmetic, small lists: ", n2, " row(s) linked as parts\n", sep = "")

})
# ---- consolidation: the rows of a project organised together (int-s2-v2.1) ----
CONSOL_MODEL <- Sys.getenv("CONSOLIDATE_MODEL", MODEL)
d$gone_why_tmp <- ""
if (!identical(Sys.getenv("CONSOLIDATE", "1"), "0")) local({
  roles <- c("result", "part of", "other measure of", "same result as", "second value of", "not a result")
  whys <- c("", "target, plan or baseline", "includes the works of partners or another programme", "rate against a target or completion rate",
            "budget, cost or co-financing", "figure of an economic model or scenario", "attendance at one event", "running of the project",
            "a dimension of one item (depth, length of each)", "misread or scrambled line", "context statistic")
  sys <- paste(
    "You organise the result rows extracted from ONE project evaluation document. Every row is a figure the document prints.",
    "You do not add, change or compute any figure: you answer with row numbers only.",
    "For EVERY row give its role:",
    "- result: an achievement of the project that stands on its own. One achievement, one result row.",
    "- part of N: a slice of the total printed in row N (by sex, age, site, district, type of work, crop, item of a list). Same kind of thing and same unit as N, or a share in %. Never larger than N.",
    "- other measure of N: the same achievement as row N counted another way (the length of the 49 canals rehabilitated; the people served by the 10 schemes built; the workshops behind the people trained).",
    "- same result as N: the same achievement with the same figure, printed again in another place (a summary and a table, a table and an annex). Point at the row to keep: prefer the row from a table, with a target.",
    "- second value of N: a different figure for the same indicator as row N (two tables that disagree, a rounded or earlier count). Point at the row to keep: the row from the results table.",
    "- not a result: give the reason.",
    "RULES. A total must be a row of the list to have parts: when only the items are there, each item is a result.",
    "Point at a row whose own role is 'result'; never at a part. Different things are not parts of one another (the toilets and the classrooms of a school; the yields of three crops; two indicators of a form that share a value).",
    "People, households or hectares are never 'part of' a count of works: they are another measure of it. Prefer the people or the area as the result when the document presents them as the achievement.",
    "A figure that includes the works of partners ('leverage', a total followed by the project's own share) is not a result; the project's own share is.",
    "When you are not sure that two rows are the same achievement, keep both as results.")
  for (pc in unique(d$project_code)) {
    k <- which(d$project_code == pc & nzchar(d$result_id) & d$relation != "earlier value of")
    if (length(k) < 2) next
    k <- k[order(d$intervention_id[k] == "project-level", d$intervention_id[k], suppressWarnings(as.integer(d$page[k])), k)]
    kind <- ifelse(nzchar(d$indicator_level[k]) & tolower(d$indicator_level[k]) != "narrative", "table", "text")
    line <- sprintf("[%d] %s%s | p.%s | %s | %s%s", seq_along(k), d$value[k], ifelse(nzchar(d$unit_stated[k]), paste0(" ", d$unit_stated[k]), ""), d$page[k], kind,
                    substr(squash(ifelse(nzchar(d$result_quote[k]), d$result_quote[k], d$result_stated[k])), 1, 150),
                    ifelse(nzchar(d$target[k]), paste0(" (target ", d$target[k], ")"), ""))
    head <- ifelse(d$intervention_id[k] == "project-level", "PROJECT LEVEL (indicators of the whole project)",
                   paste0("INTERVENTION ", sub("^.*-", "", d$intervention_id[k]), ": ", substr(squash(d$intervention_stated[k]), 1, 110)))
    body <- character(0); last <- ""
    for (z in seq_along(k)) { if (head[z] != last) { body <- c(body, "", head[z]); last <- head[z] }; body <- c(body, line[z]) }
    prompt <- paste0("PROJECT ", pc, ": ", length(k), " rows.\n", paste(body, collapse = "\n"), "\n\nGive the role of every row, 1 to ", length(k), ".")
    sig <- sprintf("%.0f", sum(utf8ToInt(prompt) * (seq_along(utf8ToInt(prompt)) %% 251 + 1)))
    cf <- file.path(INT_DIR, "raw", paste0("consolidation_", safe_name(pc), "_", gsub("[^a-z0-9]+", "-", tolower(CONSOL_MODEL)), ".json"))
    dir.create(dirname(cf), recursive = TRUE, showWarnings = FALSE)
    ans <- NULL
    if (file.exists(cf)) { old <- tryCatch(jsonlite::read_json(cf, simplifyVector = FALSE), error = function(e) NULL); if (!is.null(old) && identical(old$signature, sig)) ans <- old$rows }
    if (is.null(ans)) {
      if (DRY) { cat("  consolidation ", pc, ": no saved answer for these rows (dry run): skipped\n", sep = ""); next }
      t0 <- Sys.time()
      r <- tryCatch(chat_openai(model = CONSOL_MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = sys)$chat_structured(prompt, type = type_object(rows = type_array(items = type_object(
              row = type_integer("The number of the row, as given in brackets."),
              role = type_enum(values = roles, description = "The role of the row."),
              of = type_integer("For every role except 'result' and 'not a result': the number of the row it belongs to or repeats. 0 otherwise."),
              why = type_enum(values = whys, description = "Only for 'not a result': the reason. Empty otherwise."))))),
            error = function(e) { warning("consolidation ", pc, ": ", conditionMessage(e)); NULL })
      if (is.null(r)) next
      ans <- r$rows; if (is.data.frame(ans)) ans <- lapply(seq_len(nrow(ans)), function(i) as.list(ans[i, ]))
      jsonlite::write_json(list(signature = sig, model = CONSOL_MODEL, rows = ans), cf, auto_unbox = TRUE, pretty = TRUE)
      cat(sprintf("  consolidation %s: %d rows organised by %s in %ss\n", pc, length(k), CONSOL_MODEL, round(as.numeric(difftime(Sys.time(), t0, units = "secs")))))
    }
    role <- rep("", length(k)); of <- rep(0L, length(k)); why <- rep("", length(k))
    for (x in ans) { z <- suppressWarnings(as.integer(x$row)); if (is.na(z) || z < 1 || z > length(k)) next
      role[z] <- as.character(x$role %||% ""); o <- suppressWarnings(as.integer(x$of %||% 0)); of[z] <- if (is.na(o)) 0L else o; why[z] <- as.character(x$why %||% "") }
    of[of < 1 | of > length(k) | of == seq_along(k)] <- 0L
    # a row pointed at must itself be a result: follow one step, otherwise the row is left as it is
    for (z in which(of > 0)) if (!role[of[z]] %in% c("result", "")) { o2 <- of[of[z]]; if (o2 > 0 && o2 != z && role[o2] %in% c("result", "")) of[z] <- o2 else { role[z] <- ""; of[z] <- 0L } }
    n <- c(result = 0, part = 0, other = 0, same = 0, second = 0, not = 0)
    for (z in seq_along(k)) {
      i <- k[z]; tg <- if (of[z] > 0) k[of[z]] else NA
      # The step sees the rows, not the pages: it organises, it does not delete. A
      # row it thinks is not a result is flagged for the reviewer and stays; a link
      # the extraction gave is kept unless the step proposes another one (measured
      # on test run 5c: with deletions allowed, 13 gold results were lost).
      if (role[z] == "not a result") { addn(ifelse(seq_len(nrow(d)) == i, paste0("to check: possibly not a result (", if (nzchar(why[z])) why[z] else "no reason given", ")"), "")); n["not"] <- n["not"] + 1 }
      else if (role[z] == "result") { n["result"] <- n["result"] + 1 }
      else if (is.na(tg)) next
      else if (role[z] %in% c("part of", "other measure of")) { d$relation[i] <<- role[z]; d$part_of_result[i] <<- d$result_id[tg]; n[if (role[z] == "part of") "part" else "other"] <- n[if (role[z] == "part of") "part" else "other"] + 1 }
      else if (role[z] == "same result as") {
        d$gone_why_tmp[i] <<- "the same result as another row of the project"; n["same"] <- n["same"] + 1
        d$part_of_result[d$part_of_result == d$result_id[i] & nzchar(d$result_id[i])] <<- d$result_id[tg]
        for (f in c("baseline", "target")) if (!nzchar(d[[f]][tg]) && nzchar(d[[f]][i])) d[[f]][tg] <<- d[[f]][i]
        addn(ifelse(seq_len(nrow(d)) == tg, paste0("also reported: p. ", d$page[i]), ""))
      } else if (role[z] == "second value of") {
        d$relation[i] <<- "conflicting figure for"; d$part_of_result[i] <<- d$result_id[tg]; n["second"] <- n["second"] + 1      # the check below writes the note and removes the row
      }
    }
    cat(sprintf("  consolidation %s: %d result(s), %d part(s), %d other measure(s), %d repeat(s), %d second value(s), %d not a result, %d left as extracted\n",
                pc, n["result"], n["part"], n["other"], n["same"], n["second"], n["not"], sum(!nzchar(role))))
  }
})
# ---- acceptance checks on the links (int-s2-v2.0) ----------------------------
# Review of test run 5c: 59 of 209 links were wrong. A link is kept only when
# it can be true: the row pointed at stands on its own; a part has the unit of
# its total (or is a share in %) and is not larger than it; people, households
# or an area are never 'part of' a count of works, they are another measure of
# it; an earlier value has the unit of the value it precedes. A second value of
# a result does not get a row: it is stated in the notes of the row that
# stands, and the row from the results table stands (Lolita, 18 Nov 2026).
.lc <- c(repointed = 0, to_other_measure = 0, unlinked_units = 0, unlinked_larger = 0, earlier_set_aside = 0, second_value_noted = 0, repeat_dropped = 0)
.rm <- nzchar(d$gone_why_tmp); .rm_why <- d$gone_why_tmp
# what pointed at a row the consolidation removed stands on its own
for (i in which(nzchar(d$part_of_result) & !.rm)) { p <- match(d$part_of_result[i], d$result_id); if (!is.na(p) && .rm[p]) { d$relation[i] <- ""; d$part_of_result[i] <- "" } }
.num <- suppressWarnings(as.numeric(d$value))
.people <- c("people", "households", "jobs")
.wtok <- function(i) { w <- strsplit(gsub("[^a-z0-9]+", " ", tolower(paste(d$metric_stated[i], d$result_stated[i]))), " ")[[1]]
  unique(w[nchar(w) > 3 & !grepl("^[0-9]+$", w) & !w %in% c("number", "total", "project", "with", "from", "that", "this", "were", "have", "been")]) }
.unlink <- function(i, why) { addn(ifelse(seq_len(nrow(d)) == i, paste0("link removed: ", why), "")); d$relation[i] <<- ""; d$part_of_result[i] <<- "" }
# int-s2-v2.3, people first (Lolita, 18 Nov 2026): the people reached are the result, the number of sessions
# or workshops is the other measure. (a) a link the other way round is turned; (b) a sentence that gives one
# count of sessions and one count of people, both standing alone, is linked. Two kinds of session for one
# count of people (19 workshops and 15 study trips for 502 people) are left alone: the people have no single
# counterpart.
.people_first <- function() {
  ev <- is_event_count(d$unit_std, paste(d$unit_stated, d$metric_stated, substr(d$result_stated, 1, 160)))
  reach <- d$unit_std %in% c("people", "households")
  turned <- 0L; linked <- 0L
  for (i in which(nzchar(d$part_of_result) & d$relation %in% c("other measure of", "part of") & reach & !.rm)) {
    p <- match(d$part_of_result[i], d$result_id)
    thing <- !is.na(p) && d$unit_std[p] %in% c("", "number", "ha", "acre", "km", "m", "m3", "t", "kg", "organizations", "animals", "kW")   # v2.4: works and areas too
    if (is.na(p) || .rm[p] || nzchar(d$relation[p]) || !thing || reach[p]) next
    kids <- which(d$part_of_result == d$result_id[p] & seq_len(nrow(d)) != i)
    if (length(kids) && !all(d$unit_std[kids] %in% c("people", "households", "%"))) next   # the work has rows of its own attached: it stays the result (measured 18 Nov 2026)
    d$relation[i] <<- ""; d$part_of_result[i] <<- ""
    d$relation[p] <<- "other measure of"; d$part_of_result[p] <<- d$result_id[i]
    d$part_of_result[kids] <<- d$result_id[i]
    turned <- turned + 1L
  }
  free <- which(!nzchar(d$relation) & nzchar(d$result_id) & nzchar(d$result_quote) & !.rm)
  qk <- paste(d$project_code[free], d$document[free], squash(d$result_quote[free]))
  for (k in unique(qk[duplicated(qk)])) {
    g <- free[qk == k]; e <- g[ev[g] & !reach[g]]; r <- g[reach[g]]
    if (length(e) != 1 || length(r) != 1) next
    if (any(d$part_of_result == d$result_id[e])) d$part_of_result[d$part_of_result == d$result_id[e]] <<- d$result_id[r]
    d$relation[e] <<- "other measure of"; d$part_of_result[e] <<- d$result_id[r]; linked <- linked + 1L
  }
  cat("  people first: ", turned, " link(s) turned so that the people are the result; ", linked, " count(s) of sessions linked to the people of the same sentence\n", sep = "")
}
.people_first()
for (i in which(nzchar(d$relation) & nzchar(d$part_of_result) & !.rm)) {
  p <- match(d$part_of_result[i], d$result_id)
  if (is.na(p)) { .unlink(i, "the result it pointed at is not written"); next }
  if (nzchar(d$relation[p]) && nzchar(d$part_of_result[p])) {            # one level only
    p2 <- match(d$part_of_result[p], d$result_id)
    if (!is.na(p2) && !nzchar(d$relation[p2]) && p2 != i) { d$part_of_result[i] <- d$result_id[p2]; p <- p2; .lc["repointed"] <- .lc["repointed"] + 1 }
    else { .unlink(i, "it pointed at a row that is itself a detail"); next }
  }
  ui <- d$unit_std[i]; up <- d$unit_std[p]; same_unit <- ui == up && nzchar(ui)
  loose_unit <- ui == up || (ui %in% c("", "number") && up %in% c("", "number"))
  rel <- d$relation[i]
  if (rel == "part of") {
    if (ui == "%" && up != "%") next                                       # a share of a total
    ci <- tolower(d$category[i]); cp <- tolower(d$category[p])
    if (nzchar(ci) && nzchar(cp) && ci != cp && ui != up && "reach_people" %in% c(ci, cp) && !(ui %in% .people && up %in% .people)) {   # v2.7: only when the units differ (10 SMEs trained: 4 in one category)
      if (ci == "reach_people") { d$relation[i] <- "other measure of"; .lc["to_other_measure"] <- .lc["to_other_measure"] + 1 }
      else { .unlink(i, "a count of things cannot be part of a count of people"); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1 }
      next
    }
    if (!loose_unit) {
      if (ui %in% c(.people, "ha", "acre", "km", "m", "m3", "t", "kg") && up %in% c("", "number") && ui %in% .people) {
        d$relation[i] <- "other measure of"; .lc["to_other_measure"] <- .lc["to_other_measure"] + 1
      } else { .unlink(i, paste0("a part in '", if (nzchar(ui)) ui else "no unit", "' cannot belong to a total in '", if (nzchar(up)) up else "no unit", "'")); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1 }
      next
    }
    if (!is.na(.num[i]) && !is.na(.num[p]) && .num[i] > .num[p] * 1.0001) { .unlink(i, "the part is larger than the total"); .lc["unlinked_larger"] <- .lc["unlinked_larger"] + 1 }
  } else if (rel == "earlier value of") {
    if (!loose_unit) { .rm[i] <- TRUE; .rm_why[i] <- "mid-term figure whose unit does not match the final result it was linked to"; .lc["earlier_set_aside"] <- .lc["earlier_set_aside"] + 1 }
  } else if (rel == "conflicting figure for") {
    # int-s2-v2.16 (run 16, Lesotho): 1,156 staff trained was taken as a second value of 52 staff trained, another
    # indicator. Two values of one indicator are close to each other; values five times apart are two results.
    if (!is.na(.num[i]) && !is.na(.num[p]) && min(.num[i], .num[p]) > 0 && max(.num[i], .num[p]) / min(.num[i], .num[p]) > 5) {
      .unlink(i, paste0("said to be a second value of ", d$value[p], ", but the two figures are more than five times apart: kept as a result of its own")); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1; next }
    wa <- .wtok(i); wb <- .wtok(p)
    if (!length(wa) || !length(wb) || length(intersect(wa, wb)) / min(length(wa), length(wb)) < 0.4) {
      .unlink(i, "said to be a second value of a result whose wording is different: kept as a result of its own"); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1; next }
    if (!loose_unit) { .unlink(i, "a second value must have the unit of the first"); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1; next }
    # the row from the results table stands; the other value goes to its notes
    tab_i <- !identical(tolower(d$indicator_level[i]), "narrative") && nzchar(d$indicator_level[i])
    tab_p <- !identical(tolower(d$indicator_level[p]), "narrative") && nzchar(d$indicator_level[p])
    keep <- p; go <- i
    if (tab_i && !tab_p && !any(d$part_of_result == d$result_id[p] & seq_len(nrow(d)) != i)) { keep <- i; go <- p }
    addn(ifelse(seq_len(nrow(d)) == keep, paste0("The document also gives ", d$value[go], if (nzchar(d$unit_stated[go])) paste0(" ", d$unit_stated[go]) else "",
         " (PDF p. ", d$page[go], ")."), ""))
    if (keep == i) { d$relation[i] <- ""; d$part_of_result[i] <- "" }
    .rm[go] <- TRUE; .rm_why[go] <- "second value of a result, stated in the notes of the row that stands"; .lc["second_value_noted"] <- .lc["second_value_noted"] + 1
  } else if (rel == "other measure of") {
    if (same_unit && !is.na(.num[i]) && !is.na(.num[p]) && abs(.num[i] - .num[p]) <= 1e-9 * max(1, abs(.num[p]))) {
      .rm[i] <- TRUE; .rm_why[i] <- "the same figure in the same unit as the result it was linked to: a repeat"; .lc["repeat_dropped"] <- .lc["repeat_dropped"] + 1 }
    # int-s2-v2.16 (run 17, Rwanda): 2,513 people supported (an indicator of the project's objective) was made an other
    # measure of 192 people trained. Another measure counts in another unit; two counts of people are two results.
    else if (same_unit && ui %in% c(.people, "organizations") && !is.na(.num[i]) && !is.na(.num[p])) {
      .unlink(i, paste0("an other measure of ", d$value[p], " in the same unit: two different counts, kept as a result of its own")); .lc["unlinked_units"] <- .lc["unlinked_units"] + 1 }
  }
}
.people_first()   # again, after the checks turned parts into other measures
# rows that pointed at a row now removed stand on their own
for (i in which(nzchar(d$part_of_result) & !.rm)) { p <- match(d$part_of_result[i], d$result_id); if (!is.na(p) && .rm[p]) .unlink(i, "the result it pointed at was a second value") }
if (any(.rm)) {
  .aside_extra <- rbind(.aside_extra, data.frame(reason = .rm_why[.rm], project = d$proj[.rm], document = d$document[.rm], page = d$page[.rm], value = d$value[.rm],
    unit_stated = d$unit_stated[.rm], metric_stated = d$metric_stated[.rm], result_stated = d$result_stated[.rm], result_quote = d$result_quote[.rm], stringsAsFactors = FALSE))
  # an intervention keeps a row: its last row stays with the result cells emptied
  for (i in which(.rm)) {
    iv <- d$intervention_id[i]
    if (iv != "project-level" && !any(d$project_code == d$project_code[i] & d$intervention_id == iv & !.rm)) {
      .rm[i] <- FALSE
      for (f in c("result_stated", "result_quote", "value", "value_qualifier", "unit_stated", "baseline", "target", "year", "value_type", "category",
                  "disaggregated", "methodology_stated", "evidence_source_stated", "relation", "part_of", "part_of_result", "result_id", "result_seq")) d[[f]][i] <- ""
    }
  }
  old <- d$result_id
  d <- d[!.rm, , drop = FALSE]; notes <- notes[!.rm]
  # ids stay consecutive: renumber and carry the links over
  map <- character(0)
  for (pc in unique(d$project_code)) {
    k <- which(d$project_code == pc & nzchar(d$result_id))
    new <- sprintf("%s-R%02d", pc, seq_along(k)); map[d$result_id[k]] <- new; d$result_id[k] <- new
  }
  d$part_of_result <- ifelse(nzchar(d$part_of_result), unname(map[d$part_of_result]), "")
  d$part_of_result[is.na(d$part_of_result)] <- ""; d$relation[!nzchar(d$part_of_result) & d$relation != ""] <- ""
  for (iv in unique(paste(d$project_code, d$intervention_id))) {
    k <- which(paste(d$project_code, d$intervention_id) == iv & nzchar(d$result_id)); d$result_seq[k] <- as.character(seq_along(k)) }
}
if (!is.null(.aside_extra) && nrow(.aside_extra)) for (dir in c(INT_DIR, file.path(OUT_DIR, "lists_for_review"))) {
  f <- file.path(dir, "results_set_aside.csv"); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  prev <- if (file.exists(f)) tryCatch(read.csv(f, check.names = FALSE, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8"), error = function(e) NULL) else NULL
  ae <- .aside_extra; for (cc in names(ae)) ae[[cc]] <- as.character(ae[[cc]])
  readr::write_csv(if (!is.null(prev) && nrow(prev)) rbind(prev[, names(ae), drop = FALSE], ae) else ae, f)
}
cat("  links checked: ", paste(sprintf("%s %d", gsub("_", " ", names(.lc)), .lc), collapse = "; "), "\n", sep = "")
# ---- the quality report of the run (int-s2-v2.0) ------------------------------
# One line per project: what was written, what each check did. A project is
# flagged when it looks abnormal, so that a person reads it before it is used.
local({
  qr <- do.call(rbind, lapply(unique(d$project_code), function(pc) {
    k <- which(d$project_code == pc & nzchar(d$result_id)); ndoc <- length(unique(d$document[d$project_code == pc]))
    alone <- sum(!nzchar(d$relation[k])); linked <- sum(nzchar(d$relation[k]))
    aside <- if (!is.null(.aside_extra)) sum(gen$project_code[.aside_extra$project] == pc) else 0
    flags <- c(if (alone > 80 * ndoc) "more than 80 results per document", if (length(k) && linked / length(k) > 0.6) "more than 60% of the rows are linked rows",
               if (length(k) && aside / (length(k) + aside) > 0.3) "more than 30% of the rows were set aside by the checks",
               if (length(k) && sum(grepl("^link removed", notes[k])) / max(1, linked) > 0.3) "more than 30% of the links were removed")
    data.frame(project_code = pc, documents = ndoc, rows_written = length(k), stand_alone = alone, linked_rows = linked,
               set_aside_by_checks = aside, links_removed = sum(grepl("link removed", notes[k])), notes_on_second_values = sum(grepl("The document also gives", notes[k])),
               flag = paste(flags, collapse = "; "), stringsAsFactors = FALSE)
  }))
  for (dir in c(INT_DIR, file.path(OUT_DIR, "lists_for_review"))) readr::write_csv(qr, file.path(dir, "quality_report.csv"))
  cat("  quality report: ", sum(nzchar(qr$flag)), " project(s) flagged -> quality_report.csv\n", sep = "")
})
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
  if (grepl("village|community|ksar|ksour|douar|locality|hamlet", l)) return("village")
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
  # int-s2-v2.20 (24 Nov 2026, Lolita: "the model doesnt have to extract coordinates. the reviewers will if they agree
  # that the location had to be added"): coordinates stay empty. The same place under another project is named in
  # already_in_register_as, so that a reviewer who accepts the place can copy its coordinates (readme procedure).
  other <- REG[REG$norm == n & (tolower(REG$location_country) == tolower(ctry) | !nzchar(ctry)), , drop = FALSE]
  lvl <- loc_attr(doc, name, "level_stated")
  # int-s2-v2.20: when the document gives no level, the type is read from the place's own name ("... basin",
  # "CT ...", "... Local Forest"), else copied from the register, else 'not stated in the document' (no blank type)
  ty <- LOC_TYPE(lvl); st <- lvl
  if (place_country_form(name, ctry) || tolower(trimws(name)) == tolower(ctry)) { ty <- "country"; if (!nzchar(st)) st <- "country" }
  if (ty %in% c("", "other")) { tn <- place_type_in_name(name, LOC_TYPE); if (nzchar(tn) && tn != "other") { ty <- tn; st <- if (nzchar(st)) paste0(st, " (type read from the name)") else "read from the name" } }
  if (!nzchar(ty)) { rg <- REG[REG$norm == n & nzchar(REG$location_type) & (tolower(REG$location_country) == tolower(ctry) | !nzchar(ctry)), , drop = FALSE]
    if (nrow(rg)) { ty <- rg$location_type[1]; st <- paste0("as in the register (", rg$location_id[1], ")") } }
  if (!nzchar(ty)) { ty <- "other"; st <- "not stated in the document" }
  proposals[[key]] <<- data.frame(location_name = trimws(name), location_id = code,
    location_type = ty, location_type_stated = st,
    coordinate_latitude = "", coordinate_longitude = "", coordinate_type = "",
    location_country = ctry, admin1 = "", admin2 = "", coordinate_source = "",
    already_in_register_as = if (nrow(other)) paste(unique(other$location_id), collapse = "; ") else "",
    first_seen_project = pc, source_document = doc, stringsAsFactors = FALSE)
  code
}
d$location <- ""
# int-s2-v2.17 (run 18, readme location procedure step 4: "If no usable location is given, use the country-level code"):
# an intervention whose places the document does not name, in one country, takes the country (Djibouti: 13 rows had
# no location). The note says so.
.no_place <- which(d$scope_level == "intervention-level" & !nzchar(trimws(d$locations)))
for (i in .no_place) {
  cs <- trimws(strsplit(d$countries[i], ";")[[1]]); cs <- unique(cs[nzchar(cs)])
  if (length(cs) == 1) { d$locations[i] <- cs; d$check_note[i] <- squash(paste(d$check_note[i], "| no place named for this intervention: the country-level code (readme, location procedure step 4)")) }
}
# int-s2-v2.20 (24 Nov 2026, study of places): before the codes, a list written as one name is split into its places;
# the country under another form and the whole country in words become the country; the places of an intervention
# whose only work is a master plan, a feasibility study, a proposal or a flagship programme are its subject, not
# places of implementation: the intervention takes the country and the names go to the notes (Rwanda: five lakes,
# Volcanoes Region districts). Each change is written in the location source.
.pre_note <- rep("", nrow(d))
for (i in which(nzchar(d$locations))) {
  nms <- trimws(strsplit(d$locations[i], ";")[[1]]); nms <- nms[nzchar(nms)]
  ctry <- trimws(strsplit(d$countries[i], ";")[[1]])[1] %||% ""; if (is.na(ctry)) ctry <- ""
  plan <- d$scope_level[i] == "intervention-level" && place_plan_only(d$intervention_stated[i])
  out <- character(0); why <- character(0)
  for (nm in nms) {
    if (nzchar(ctry) && tolower(nm) == tolower(ctry)) { out <- c(out, ctry); next }
    if (nzchar(ctry) && place_country_form(nm, ctry)) { out <- c(out, ctry); why <- c(why, sprintf("'%s' is the country", nm)); next }
    if (nzchar(ctry) && place_whole_country(nm)) { out <- c(out, ctry); why <- c(why, sprintf("'%s' read as the whole country", nm)); next }
    if (plan && nzchar(ctry)) { out <- c(out, ctry); why <- c(why, sprintf("'%s' is the subject of the plan, study or proposal, not a place where it was implemented", nm)); next }
    sp <- place_split_list(nm)
    if (!identical(sp, nm)) why <- c(why, sprintf("'%s' is a list: %s", nm, paste(sp, collapse = ", ")))
    out <- c(out, sp)
  }
  out <- unique(out)
  if (length(why)) { d$locations[i] <- paste(out, collapse = "; "); .pre_note[i] <- paste0("Place names: ", paste(why, collapse = "; "), ".") }
}
cat("  place names read as the country, split or set aside before coding:", sum(nzchar(.pre_note)), "row(s)\n")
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
# int-s2-v2.16 (run 17): a metric_stated that is only a copied clause of figures ("going from 30% (baseline) to 98%")
# says nothing of what is counted: the statement is coded instead
.met_ok <- nzchar(d$metric_stated) & !(grepl("[0-9]", d$metric_stated) & grepl("\\b(baseline|target|from|to)\\b", tolower(d$metric_stated)) &
                                       !grepl("[a-z]{4,}", gsub("\\b(going|from|baseline|target|to|reached|reaching|increased?|percent)\\b", "", tolower(d$metric_stated))))
met_txt <- ifelse(has_res, paste0(ifelse(.met_ok, d$metric_stated, d$result_stated), " || ", d$unit_stated), "")
cm <- code_field("result_metric (what a project result counts)", met_txt, OPT$result_metric, DEFS$result_metric, metric_det)
d$result_metric <- cm$value
# a result always has a metric: when the coding returns none, 'other' with a note (run 17: one empty cell)
addn(ifelse(has_res & !nzchar(d$result_metric), "result_metric: no option decided, coded other", ""))
d$result_metric[has_res & !nzchar(d$result_metric)] <- "other"
conflict <- metric_option_conflict(d$result_metric, ifelse(nzchar(d$metric_stated), d$metric_stated, d$result_stated), "")
d$result_metric[conflict & has_res] <- "other"
# int-s2-v2.18 (run 18): an option must fit the unit of the figure. 2,300 kg/ha was coded 'irrigated land' (Malawi),
# 72 jobs 'women beneficiaries' (Namibia), a 47% survival rate 'trees planted' (Comoros), 58.5 million head of
# livestock under climate-smart practices 'livestock distributed' (Kenya). Such rows are coded again, offered only
# the options that fit their unit; the note keeps the first choice.
.MU <- list(people = c("people", "households", "%", "number", ""), org = c("organizations", "number", "%", ""),
            land = c("ha", "acre", "%", ""), rate = c("kg/ha", "t/ha", "kg/acre", "%", "currency", "kg", "t", "number", "per m3", ""),
            jobs = c("jobs", "people", "person-days", "person-months", "number", "%", ""))
.MU_EXTRA <- list("biodiversity landscapes conserved" = c("ha", "acre", "%", "number", ""), "terrestrial protected areas" = c("ha", "acre", "%", "number", ""),
                  "trees planted" = c("number", "ha", "acre", ""), "livestock distributed" = c("animals", "number", ""))
metric_fits_unit <- function(option, u, unit_stated = "", text = "", metric_stated = "") {
  if (!nzchar(option) || option == "other") return(TRUE)
  ok <- if (!is.null(.MU_EXTRA[[option]])) u %in% .MU_EXTRA[[option]] else {
    kind <- unname(METRIC_KIND[option]); if (is.na(kind) || is.null(.MU[[kind]])) TRUE else u %in% .MU[[kind]] }
  # a count of women: the unit or the indicator's name says women ("[WOMEN]-Direct Beneficiaries"), or the figure is a share
  if (ok && option == "women beneficiaries" && u != "%") ok <- grepl("wom[ae]n|female|girls?|femmes|mothers|wives", tolower(paste(unit_stated, metric_stated)))
  # livestock 'under' practices or technologies is not livestock handed out
  if (ok && option == "livestock distributed") ok <- !grepl("\\bunder (timps?|the project|climate|improved|sustainable|cs[a-z]*|practices|technolog)", tolower(text))
  ok
}
local({
  bad <- which(has_res & !mapply(metric_fits_unit, d$result_metric, d$unit_std, d$unit_stated, paste(d$metric_stated, d$result_quote), d$metric_stated))
  if (!length(bad)) { cat("  result_metric: every option fits the unit of its figure\n"); return(invisible()) }
  first <- d$result_metric[bad]
  for (u in unique(d$unit_std[bad])) {
    k <- bad[d$unit_std[bad] == u]
    opts <- OPT$result_metric[vapply(OPT$result_metric, function(o) metric_fits_unit(o, u, "", ""), logical(1))]
    opts <- setdiff(opts, unique(d$result_metric[k]))
    if (!"other" %in% opts) opts <- c(opts, "other")
    v <- code_field(paste0("result_metric (what a project result counts; the figure is in ", if (nzchar(u)) u else "no unit", ", choose an option that counts that)"),
                    met_txt[k], opts, DEFS$result_metric, NULL)$value
    v[!nzchar(v)] <- "other"
    d$result_metric[k] <<- v
  }
  still <- bad[!mapply(metric_fits_unit, d$result_metric[bad], d$unit_std[bad], d$unit_stated[bad], paste(d$metric_stated[bad], d$result_quote[bad]), d$metric_stated[bad])]
  d$result_metric[still] <<- "other"
  addn(ifelse(seq_len(nrow(d)) %in% bad, paste0("result_metric: '", first[match(seq_len(nrow(d)), bad)], "' does not fit the unit (", d$unit_std, " ", d$unit_stated, "), coded again: ", d$result_metric), ""))
  cat("  result_metric: ", length(bad), " option(s) did not fit the unit of their figure and were coded again\n", sep = "")
})
# int-s2-v2.15: 'indirectly' just before the figure; a part by sex takes the metric of its total
.BEN <- c("direct beneficiaries", "total beneficiaries", "indirect beneficiaries", "individuals (no specified group)")
for (i in which(has_res & nzchar(d$value)))
  if (d$result_metric[i] %in% c(.BEN, "other") && rc_indirect(d$result_quote[i], d$value[i])) d$result_metric[i] <- "indirect beneficiaries"
.pk <- match(d$link_key, d$rowkey)
for (i in which(has_res & d$relation == "part of" & !is.na(.pk))) {
  g <- rc_sex_group(d$result_stated[i]); if (!nzchar(g)) next
  pm <- d$result_metric[.pk[i]]
  d$result_metric[i] <- if (pm %in% .BEN && g == "women") "women beneficiaries" else pm
  if (!nzchar(d$disaggregated[i])) d$disaggregated[i] <- paste0(g, ": ", d$value[i], if (identical(d$unit_std[i], "%")) "%" else "")
}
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
# int-s2-v2.16 (column criteria): a value reported for an indicator of the results table is routine monitoring data
# when the document states no other method (run 16: 103 of 117 indicator values were 'unclear/not stated')
.ind_val <- has_res & !nzchar(cmm$value) & tolower(d$indicator_level) %in% c("outcome", "output")
d$evidence_methodology <- ifelse(has_res, ifelse(nzchar(cmm$value), cmm$value, ifelse(.ind_val, "routine monitoring data", "unclear/not stated")), "")
addn(ifelse(.ind_val, "evidence methodology: a value of the results table, so routine monitoring data (column criteria)", ""))

# int-s2-v2.18 (run 18, Morocco: rows of the results table on PDF page 67 cited page 66 and marked verified, because
# the extraction check accepts the pages either side): the cited page is the page that prints the quote
local({
  qn <- function(x) trimws(gsub("[^a-z0-9]+", " ", tolower(x)))
  n <- 0L
  for (i in which(has_res & nzchar(d$result_quote) & nzchar(d$page))) {
    pg <- suppressWarnings(as.integer(d$page[i])); if (is.na(pg)) next
    seg <- strsplit(d$result_quote[i], "\\s*(\\.\\.\\.|…| // )\\s*")[[1]]; seg <- seg[nchar(seg) >= 15]
    if (!length(seg)) next
    q <- qn(substr(seg[1], 1, 160)); if (nchar(q) < 12) next
    on <- function(p) { x <- .page_text(d$document[i], p); nzchar(x) && grepl(q, qn(x), fixed = TRUE) }
    if (on(pg)) next
    alt <- c(pg - 1L, pg + 1L); hit <- alt[vapply(alt, on, logical(1))]
    if (length(hit) != 1) next
    addn(ifelse(seq_len(nrow(d)) == i, paste0("page: cited p. ", pg, ", the quote is printed on p. ", hit), ""))
    d$page[i] <<- as.character(hit); n <- n + 1L
  }
  cat("  cited pages: ", n, " row(s) moved to the page that prints the quote\n", sep = "")
})
# int-s2-v2.15: a baseline or target is kept only when the quote prints that number in that role
# (.page_text is defined before the exclusions, int-s2-v2.16)
.n_bt <- 0L; .DOCL <- list()
for (i in which(has_res & (nzchar(d$baseline) | nzchar(d$target)))) {
  if (is.null(.DOCL[[d$document[i]]])) { invisible(.page_text(d$document[i], 1L)); .DOCL[[d$document[i]]] <- rc_doc_lines(.PGT[[d$document[i]]]) }
  pg2 <- suppressWarnings(as.integer(d$page[i]))
  b <- rc_bt_check(d$value[i], d$baseline[i], d$target[i], d$result_quote[i],   # the quote, then table lines of the document under role headings
                   tolower(paste(.page_text(d$document[i], pg2 - 1L), .page_text(d$document[i], pg2), .page_text(d$document[i], pg2 + 1L))), .DOCL[[d$document[i]]],
                   paste(d$metric_stated[i], d$result_stated[i], d$unit_stated[i]))
  if (nzchar(b$note)) { d$check_note[i] <- squash(paste(d$check_note[i], "|", b$note)); .n_bt <- .n_bt + 1L }
  d$baseline[i] <- b$baseline; d$target[i] <- b$target
}
cat("  baseline/target: ", .n_bt, " row(s) corrected or emptied (not printed in that role)\n", sep = "")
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
  ifelse(yr_fb, "| result year: not stated for this result; the project closing year is entered", ""),
  d$check_note))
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

# int-s2-v2.5: quotes for places and for baselines and targets, found in the page text of the reading step
.BLK <- local({
  docs <- unique(basename(d$document)); docs <- docs[nzchar(docs)]
  if (!length(docs)) return(NULL)
  led <- tryCatch(read.csv(file.path(GL_ROOT, "04_Screening", "scope_screen.csv"), stringsAsFactors = FALSE, fileEncoding = "UTF-8-BOM"), error = function(e) NULL)
  rows <- lapply(docs, function(doc) {
    path <- ""
    if (!is.null(led)) { k <- which(tolower(led$filename) == tolower(doc)); if (length(k)) path <- file.path(DOCS_ROOT, led$folder[k[1]], led$filename[k[1]]) }
    if (!nzchar(path) || !file.exists(path)) { f <- list.files(DOCS_ROOT, pattern = paste0("^", gsub("([][{}()+*^$|\\\\?.])", "\\\\\\1", doc), "$"), recursive = TRUE, full.names = TRUE); path <- if (length(f)) f[1] else "" }
    if (!nzchar(path)) return(NULL)
    pg <- tryCatch(suppressMessages(pdftools::pdf_text(path)), error = function(e) NULL)
    if (is.null(pg)) return(NULL)
    data.frame(document = doc, page = as.character(seq_along(pg)), text = squash(pg), stringsAsFactors = FALSE)
  })
  B <- do.call(rbind, rows[!vapply(rows, is.null, logical(1))])
  if (is.null(B) || !nrow(B)) return(NULL)
  B$key <- tolower(sub("\\.pdf$", "", B$document, ignore.case = TRUE))
  B$low <- tolower(B$text)
  cat("  page text for quotes: ", length(unique(B$document)), " document(s), ", nrow(B), " page(s)\n", sep = "")
  B
})
.norm_txt <- function(x) tolower(iconv(squash(x), to = "ASCII//TRANSLIT", sub = "?"))
.sentence_at <- function(txt, pos, len) {
  a <- max(1, pos - 220); b <- min(nchar(txt), pos + len + 220)
  left <- substr(txt, a, pos - 1); right <- substr(txt, pos, b)
  s <- regexpr("[.;:!?] [A-Z(\"0-9][^.;:!?]*$", left, perl = TRUE)
  start <- if (s > 0) a + s + 1 else a
  e <- regexpr("[.;!?](\\s|$)", substr(right, len + 1, nchar(right)), perl = TRUE)
  end <- if (e > 0) pos + len + e - 1 else b
  squash(substr(txt, start, end))
}
# the sentence of document(s) `docs` that names `name`, preferring page(s) `pages`; "" when it is not in the text
.place_quote <- function(docs, name, pages = character(0)) {
  if (is.null(.BLK) || !nzchar(name)) return("")
  keys <- tolower(sub("\\.pdf$", "", basename(docs), ignore.case = TRUE))
  b <- .BLK[.BLK$key %in% keys, , drop = FALSE]
  if (!nrow(b)) return("")
  pat_of <- function(s) {
    ch <- strsplit(tolower(squash(s)), "")[[1]]
    paste(vapply(ch, function(c) if (grepl("[ -]", c)) "[^a-z0-9]*" else if (grepl("[a-z0-9]", c)) paste0(c, "[^a-z0-9\\s]?") else "[^a-z0-9\\s]?", character(1)), collapse = "")
  }
  find <- function(pat) which(grepl(pat, b$low, perl = TRUE))
  pat <- pat_of(name); if (nchar(squash(name)) <= 6) pat <- paste0("\\b", pat, "\\b"); hit <- find(pat)   # int-s2-v2.11: short names as whole words
  if (!length(hit)) { w <- strsplit(tolower(squash(name)), "[ -]")[[1]]; w <- w[nchar(w) > 3]; if (length(w)) { pat <- paste0("\\b", pat_of(w[1]), "\\b"); hit <- find(pat) } }
  if (!length(hit)) return("")
  pg <- unlist(regmatches(pages, gregexpr("[0-9]+", pages)))
  hit <- hit[order(!(b$page[hit] %in% pg), as.integer(b$page[hit]))]
  for (i in hit) {
    low <- b$low[i]; m <- gregexpr(pat, low, perl = TRUE)[[1]]
    for (z in seq_along(m)) {
      s <- .sentence_at(b$text[i], m[z], attr(m, "match.length")[z])
      if (grepl("http|www\\.", s)) next
      return(paste0("\"", substr(s, 1, 300), "\" (PDF p. ", b$page[i], ")"))
    }
  }
  ""
}
.places_quoted <- function(docs, names, pages = character(0)) {
  names <- unique(trimws(names)); names <- names[nzchar(names)]
  if (!length(names)) return("")
  paste(vapply(names, function(nm) { q <- .place_quote(docs, nm, pages); paste0(nm, ": ", if (nzchar(q)) q else "named in the extraction; not found in the page text") }, character(1)), collapse = " | ")
}
# int-s2-v2.13 (decision of Lolita, 19 Nov 2026): a place named only as an end of a road, track or canal is not a
# location. It goes in the place notes of the row and is not coded (Djibouti: the Bolli-Adailou rural road). A place
# also named in another context stays (Chikwawa and Nsanje are districts and the ends of a road in Malawi).
.LINEAR <- "(rural\\s+|feeder\\s+|access\\s+)?(roads?|tracks?|routes?|pistes?|canals?|pipelines?|dykes?|highways?)"
.road_end_only <- function(doc, name) {
  if (is.null(.BLK) || !nzchar(name)) return(FALSE)
  keys <- tolower(sub("\\.pdf$", "", basename(doc), ignore.case = TRUE))
  lows <- .BLK$low[.BLK$key %in% keys]
  if (!length(lows)) return(FALSE)
  n <- gsub("([.^$|()\\[\\]{}*+?\\\\])", "\\\\\\1", tolower(squash(name)), perl = TRUE)
  n <- gsub(" ", "\\\\s+", n, fixed = TRUE)
  pat <- paste0("\\b", n, "\\b")
  W <- "[[:alpha:]'\u2019]+"; D <- "\\s*[-\u2013\u2014/]\\s*"
  ends <- c(paste0("\\b", n, D, W, "(\\s+", W, "){0,2}?\\s+", .LINEAR, "\\b"),
            paste0(W, D, n, "(\\s+", W, "){0,2}?\\s+", .LINEAR, "\\b"),
            paste0(.LINEAR, "[^.;]{0,60}?\\b", W, D, n, "\\b"),
            paste0(.LINEAR, "[^.;]{0,60}?\\b", n, D, W),
            paste0(.LINEAR, "[^.;]{0,40}?\\b(between|from)\\s+", n, "\\s+(and|to)\\b"),
            paste0(.LINEAR, "[^.;]{0,40}?\\b(between|from)\\s+[^.;]{1,40}?\\s+(and|to)\\s+", n, "\\b"))
  n_all <- 0L; n_end <- 0L
  for (low in lows) {
    m <- gregexpr(pat, low, perl = TRUE)[[1]]
    if (m[1] < 0) next
    for (z in seq_along(m)) {
      n_all <- n_all + 1L
      win <- substr(low, max(1, m[z] - 90), m[z] + attr(m, "match.length")[z] + 90)
      if (any(vapply(ends, function(e) grepl(e, win, perl = TRUE), logical(1)))) n_end <- n_end + 1L
    }
  }
  n_all > 0 && n_end == n_all
}
# int-s2-v2.14: names that are not places (descriptions, organisations, places named only inside an organisation's name)
.GENERIC_PLACE <- "\\b(project|projects|target|targeted|focal|structures?|actors?|partners?|beneficiar\\w*|participating|selected|various|several|stakeholders?|management|municipalities|communities|households|areas)\\b"
.ACT <- tryCatch({ source(file.path(REPO, "R", "00_shared", "actor_names.R")); actor_registry(TEMPLATE_XLSX) }, error = function(e) NULL)
.ACT_FORMS <- if (is.null(.ACT)) character(0) else unique(tolower(trimws(c(.ACT$name, .ACT$acro[nchar(.ACT$acro) >= 3]))))
.COUNTRY_NAMES <- tolower(c(OPT$country_name %||% character(0), "morocco", "ethiopia", "kenya", "malawi", "namibia", "rwanda", "djibouti", "zambia", "lesotho", "comoros", "eritrea", "the gambia", "gambia"))
.org_name_only <- function(doc, name) {
  if (is.null(.BLK) || !nzchar(name) || tolower(name) %in% .COUNTRY_NAMES) return(FALSE)
  keys <- tolower(sub("\\.pdf$", "", basename(doc), ignore.case = TRUE))
  lows <- .BLK$low[.BLK$key %in% keys]
  if (!length(lows)) return(FALSE)
  n <- gsub("([.^$|()\\[\\]{}*+?\\\\])", "\\\\\\1", tolower(squash(name)), perl = TRUE)
  n <- gsub(" ", "\\\\s+", n, fixed = TRUE)
  org <- paste0("\\b(office|agency|ministry|directorate|delegation|department|commission|authority|bureau|institute|university|association|cooperative|union|federation|company|corporation)\\b[^.;:]{0,60}?\\b", n, "\\b")
  # int-s2-v2.20: the organisation word may also follow the name ("Sinda Women's Association", Zambia)
  org_after <- paste0("\\b", n, "\\b(\\s+[[:alpha:]'’]+){0,3}?\\s+(association|cooperative|union|federation|club|society|company|committee|group)\\b")
  n_all <- 0L; n_org <- 0L
  for (low in lows) {
    m <- gregexpr(paste0("\\b", n, "\\b"), low, perl = TRUE)[[1]]
    if (m[1] < 0) next
    for (z in seq_along(m)) {
      n_all <- n_all + 1L
      win <- substr(low, max(1, m[z] - 90), m[z] + attr(m, "match.length")[z])
      win2 <- substr(low, m[z], m[z] + attr(m, "match.length")[z] + 60)
      if (grepl(org, win, perl = TRUE) || grepl(org_after, win2, perl = TRUE)) n_org <- n_org + 1L
    }
  }
  n_all > 0 && n_org == n_all
}
.defined_abbrev <- function(doc, name) {
  nm <- squash(name)
  if (nm != toupper(nm) || !grepl("[A-Z]{2}", nm) || nchar(gsub("[^A-Z]", "", nm)) > 10 || tolower(nm) %in% .COUNTRY_NAMES) return(FALSE)
  keys <- tolower(sub("\\.pdf$", "", basename(doc), ignore.case = TRUE))
  lows <- .BLK$low[.BLK$key %in% keys]
  if (!length(lows)) return(FALSE)
  n <- gsub("([.^$|()\\[\\]{}*+?\\\\])", "\\\\\\1", tolower(nm), perl = TRUE)
  any(grepl(paste0("\\(", n, "\\)|\\b", n, "\\s*[:=]\\s*[a-z]"), lows, perl = TRUE))
}
.not_a_place <- function(doc, name) {
  nm <- squash(name)
  if (!nzchar(nm) || tolower(nm) %in% c("unspecified", "not reported", "n/a")) return("")
  if (!grepl("[A-Z]", nm) || grepl(.GENERIC_PLACE, nm, ignore.case = TRUE, perl = TRUE)) return("a description, not the name of a place")
  if (tolower(nm) %in% .ACT_FORMS && !tolower(nm) %in% .COUNTRY_NAMES) return("an organisation")
  pp <- place_name_problem(nm); if (nzchar(pp)) return(pp)   # int-s2-v2.20: level words, phrases, organisations
  if (.defined_abbrev(doc, nm)) return("an abbreviation the document defines")
  if (.road_end_only(doc, nm)) return("named only as an end of a road, track or canal")
  if (.org_name_only(doc, nm)) return("named only inside the name of an organisation")
  ""
}
.road_note <- rep("", nrow(d)); .road_dropped <- character(0); .re_cache <- list()
for (i in which(nzchar(d$locations))) {
  nms <- trimws(strsplit(d$locations[i], ";")[[1]]); nms <- nms[nzchar(nms)]
  why <- vapply(nms, function(nm) { k <- paste(d$document[i], nm); if (is.null(.re_cache[[k]])) .re_cache[[k]] <<- .not_a_place(d$document[i], nm); .re_cache[[k]] }, character(1))
  re <- nzchar(why)
  if (!any(re)) next
  ctry <- trimws(strsplit(d$countries[i], ";")[[1]])[1] %||% ""
  if (is.na(ctry)) ctry <- ""
  drop <- vapply(nms[re], function(nm) { c2 <- loc_attr(d$document[i], nm, "country"); loc_code(nm, d$project_code[i], d$document[i], if (nzchar(c2)) c2 else ctry) }, character(1))
  keep_n <- nms[!re]; keep_c <- setdiff(trimws(strsplit(d$location[i], ";")[[1]]), drop)
  if (!length(keep_c)) { keep_n <- ctry; keep_c <- loc_code(ctry, d$project_code[i], d$document[i], ctry) }
  d$locations[i] <- paste(keep_n, collapse = "; "); d$location[i] <- paste(unique(keep_c), collapse = "; ")
  .road_note[i] <- paste0("Not coded as places, in the notes: ", paste(sprintf("%s (%s)", nms[re], why[re]), collapse = "; "), ".")
  .road_dropped <- c(.road_dropped, drop)
}
.used_codes <- unique(trimws(unlist(strsplit(d$location, ";"))))
for (k in names(proposals)) if (proposals[[k]]$location_id %in% setdiff(.road_dropped, .used_codes)) proposals[[k]] <- NULL
cat("  names that are not places (descriptions, organisations, road ends): ", sum(nzchar(.road_note)), " row(s); ", length(unique(.road_dropped)), " name(s) moved to the notes\n", sep = "")
# int-s2-v2.20: two spellings of one place in one project get one code (Tighfert / Tighfarte, Middle / Intermediate
# Gheris basin): the lower code is kept, its type taken from the other when it has none; countries are left alone
local({
  used <- unique(trimws(unlist(strsplit(d$location, ";")))); used <- used[nzchar(used)]
  if (!length(proposals)) return(invisible())
  pp <- do.call(rbind, unname(proposals))
  pp <- pp[pp$location_id %in% used & pp$location_type != "country", , drop = FALSE]
  remap <- character(0)
  for (pc in unique(pp$first_seen_project)) {
    q <- pp[pp$first_seen_project == pc, , drop = FALSE]
    if (nrow(q) < 2) next
    q <- q[order(suppressWarnings(as.integer(sub("^.*\\.", "", q$location_id)))), , drop = FALSE]
    for (a in seq_len(nrow(q))) for (b in seq_len(nrow(q))) {
      if (b <= a || q$location_id[a] %in% names(remap) || q$location_id[b] %in% names(remap) || q$location_id[a] == q$location_id[b]) next
      # a name joining two places with a dash is a road or a link between them, not another spelling (Balaka- Utale, Malawi)
      if (any(grepl("[[:alpha:]]\\s*[-–—]\\s*[[:upper:]]", c(q$location_name[a], q$location_name[b]), perl = TRUE))) next
      ca <- .pl_iso(q$location_country[a]); cb <- .pl_iso(q$location_country[b])   # "Morocco" and "Kingdom of Morocco" are one country
      same_ctry <- (!is.na(ca) && !is.na(cb) && ca == cb) || tolower(q$location_country[a]) == tolower(q$location_country[b])
      if (same_ctry && same_place(q$location_name[a], q$location_name[b]))
        remap[q$location_id[b]] <- q$location_id[a]
    }
  }
  if (!length(remap)) return(invisible())
  d$location <<- vapply(d$location, function(s) { v <- trimws(strsplit(s, ";")[[1]]); v <- ifelse(v %in% names(remap), unname(remap[v]), v)
    paste(unique(v[nzchar(v)]), collapse = "; ") }, character(1), USE.NAMES = FALSE)
  for (k in names(proposals)) {
    id <- proposals[[k]]$location_id
    if (id %in% names(remap)) {
      keep <- which(vapply(proposals, function(x) x$location_id == remap[[id]], logical(1)))
      if (length(keep) && proposals[[keep[1]]]$location_type %in% c("", "other") && !proposals[[k]]$location_type %in% c("", "other")) {
        proposals[[keep[1]]]$location_type <<- proposals[[k]]$location_type; proposals[[keep[1]]]$location_type_stated <<- proposals[[k]]$location_type_stated }
      proposals[[k]] <<- NULL
    }
  }
  cat("  two spellings of one place given one code:", length(remap), "-", paste(sprintf("%s -> %s", names(remap), remap), collapse = ", "), "\n")
})
.pq_cache <- list()
d$location_source <- vapply(seq_len(nrow(d)), function(i) {
  if (!nzchar(d$locations[i])) return("")
  nms <- trimws(strsplit(d$locations[i], ";", fixed = TRUE)[[1]])
  k <- paste(d$document[i], d$locations[i], d$page[i])
  if (is.null(.pq_cache[[k]])) .pq_cache[[k]] <<- .places_quoted(d$document[i], nms, d$page[i])
  .pq_cache[[k]]
}, character(1))
d$location_source <- ifelse(nzchar(.road_note), squash(paste(d$location_source, "|", .road_note)), d$location_source)
d$location_source <- ifelse(nzchar(.pre_note), squash(paste(d$location_source, "|", .pre_note)), d$location_source)   # int-s2-v2.20
d$location_source <- sub("^\\| ", "", d$location_source)
# int-s2-v2.15: a figure credited to another funder or programme in its sentence or just before it: for the reviewer
local({
  own <- setNames(apply(gen[, intersect(c("project_title", "project_lead_name", "project_lead_source", "funder_source", "implementor_source"), names(gen)), drop = FALSE], 1, paste, collapse = " "), gen$project_code)
  n <- 0L
  for (i in which(nzchar(d$result_id) & nzchar(d$result_quote))) {
    ctx <- .ctx_before(d$document[i], d$page[i], d$result_quote[i], 400)   # int-s2-v2.16: the paragraph before, on the cited page or either side
    f <- rc_other_funder(d$result_quote[i], d$value[i], paste(own[d$project_code[i]], d$intervention_stated[i], rc_source_funder(d$document[i])), ctx)
    if (nzchar(f)) { d$result_notes[i] <<- squash(paste(d$result_notes[i], f)); n <- n + 1L }
  }
  cat("  figures credited to another funder or programme (for the reviewer): ", n, "\n", sep = "")
})
# int-s2-v2.21 (25 Nov 2026, Lolita: "I want quote only"): the narrative fields are the document's words
# (00_shared/quote_gate.R). intervention_stated is the model's quote of the intervention, result_stated the part of the
# result's quote that prints the value (one sentence, or one row of a table), when that quote is printed in the
# document; otherwise the field keeps only what is printed, and is empty when nothing is. The rationale, GESI,
# subsector and method fields keep their printed passages only. Replaces v2.8 and v2.9 (statements built as sentences).
source(file.path(REPO, "R", "00_shared", "page_locator.R"))
source(file.path(REPO, "R", "00_shared", "quote_gate.R"))
.qg_value_part <- function(txt, value) {
  v <- suppressWarnings(as.numeric(value))
  parts <- trimws(strsplit(txt, "\\s+//\\s+|;\\s+|(?<=[.!?])\\s+(?=[A-Z0-9(\"])", perl = TRUE)[[1]])
  parts <- parts[nzchar(parts)]
  if (is.na(v) || length(parts) < 2) return(txt)
  forms <- unique(c(format(v, scientific = FALSE, trim = TRUE), formatC(v, format = "f", big.mark = ",", digits = if (v == round(v)) 0 else 2),
                    formatC(v, format = "f", big.mark = " ", digits = if (v == round(v)) 0 else 2)))
  vt <- unique(vapply(forms, function(f) paste(qg_tok(f), collapse = " "), character(1)))
  for (pt in parts) {
    tk <- paste0(" ", paste(qg_tok(pt), collapse = " "), " ")
    if (length(qg_tok(pt)) >= 2 && any(vapply(vt, function(x) grepl(paste0(" ", x, " "), tk, fixed = TRUE), logical(1)))) return(pt)
  }
  txt
}
.stated_model <- d$result_stated   # the model's own sentence, read only to complete a bare % unit below
.qn <- c(intervention = 0L, intervention_empty = 0L, result = 0L, result_empty = 0L, passages = 0L, emptied = 0L)
.rat_src <- rep("", nrow(d))
for (i in seq_len(nrow(d))) {
  dd <- d$document[i]
  if (nzchar(d$intervention_stated[i]) && !tolower(d$intervention_stated[i]) %in% QG_EMPTY) {
    q <- if (nzchar(d$intervention_quote[i])) qg_keep(dd, d$intervention_quote[i]) else NULL
    if (!is.null(q) && length(q$kept)) {
      if (!identical(d$intervention_stated[i], q$text)) { d$intervention_stated[i] <- q$text; .qn["intervention"] <- .qn["intervention"] + 1L }
    } else {
      k <- qg_keep(dd, d$intervention_stated[i])
      if (!k$all_ok) {
        d$intervention_stated[i] <- k$text
        if (!length(k$kept)) { .qn["intervention_empty"] <- .qn["intervention_empty"] + 1L
          d$notes[i] <- squash(paste(d$notes[i], "No quote: the intervention as given is not printed in the document.")) }
      }
    }
  }
  if (nzchar(d$result_id[i])) {
    q <- if (nzchar(d$result_quote[i])) qg_keep(dd, d$result_quote[i]) else NULL
    if (!is.null(q) && length(q$kept)) {
      new <- .qg_value_part(q$text, d$value[i])
      if (!identical(d$result_stated[i], new)) { d$result_stated[i] <- new; .qn["result"] <- .qn["result"] + 1L }
    } else {
      k <- qg_keep(dd, d$result_stated[i])
      if (!k$all_ok) {
        d$result_stated[i] <- k$text
        if (!length(k$kept)) { .qn["result_empty"] <- .qn["result_empty"] + 1L
          d$result_notes[i] <- squash(paste(d$result_notes[i], "No quote: the statement given is not printed in the document; check the value on its page.")) }
      }
    }
  }
  rk <- list()
  for (f in c("rationale_climate", "rationale_nonclimate", "rationale_stated", "GESI_stated", "subsector_stated", "evidence_methodology_stated")) {
    if (!f %in% names(d)) next
    k <- qg_keep(dd, d[[f]][i])
    if (!k$all_ok) {
      d[[f]][i] <- k$text; .qn["passages"] <- .qn["passages"] + k$dropped
      if (!length(k$kept)) .qn["emptied"] <- .qn["emptied"] + 1L
    }
    rk[[f]] <- k
  }
  rr <- rk[intersect(c("rationale_climate", "rationale_nonclimate", "rationale_stated"), names(rk))]
  .rat_src[i] <- qg_cite_passages(unlist(lapply(rr, `[[`, "kept")), unlist(lapply(rr, function(z) z$docs %||% character(0))),
                                  unlist(lapply(rr, function(z) z$pages %||% integer(0))))
}
d$GESI_intervention <- d$GESI_stated
d$intervention_text_type <- ifelse(nzchar(d$intervention_stated) & !tolower(d$intervention_stated) %in% QG_EMPTY, "quoted", "")
d$result_text_type <- ifelse(nzchar(d$result_id) & nzchar(d$result_stated), "quoted", "")
cat("  quotes only: intervention = its quote in ", .qn["intervention"], " row(s), emptied in ", .qn["intervention_empty"],
    "; result_stated = its quote in ", .qn["result"], " row(s), emptied in ", .qn["result_empty"],
    "; rationale, GESI, subsector and method: ", .qn["passages"], " passage(s) not printed removed, ", .qn["emptied"], " field(s) left empty
", sep = "")
d$intervention_stated_source <- src(ifelse(nzchar(d$intervention_quote), d$intervention_quote, d$intervention_stated), d$intervention_page, d$intervention_check)
# int-s2-v2.21: each printed passage of the rationale with the page that prints it (before: the three fields joined)
d$rationale_source <- ifelse(iv, .rat_src, "")
d$target_beneficiary_source <- src(d$target_beneficiary_stated, d$target_beneficiary_page)
d$GESI_source <- src(d$GESI_stated, d$GESI_page)
d$result_source <- src(ifelse(nzchar(d$result_quote), d$result_quote, d$result_stated), d$page,
                       ifelse(nzchar(d$value_check), paste0("value ", d$value_check, ifelse(nzchar(d$quote_check), paste0(", quote ", d$quote_check), "")), d$quote_check))
d$baseline_target_source <- vapply(seq_len(nrow(d)), function(i) {
  if (!nzchar(d$baseline[i]) && !nzchar(d$target[i])) return("")
  vals <- c(d$target[i], d$baseline[i]); vals <- vals[nzchar(vals) & vals != "0"]
  if (!length(vals)) return(src(if (nzchar(d$result_quote[i])) d$result_quote[i] else d$result_stated[i], d$page[i]))
  q <- if (nzchar(d$result_quote[i])) d$result_quote[i] else d$result_stated[i]
  if (length(vals) && all(vapply(vals, function(v) isTRUE(value_in_quote(v, q)), logical(1)))) return(src(q, d$page[i]))
  # otherwise the sentence of the cited page that prints the target (or the baseline)
  for (v in vals) {
    if (is.null(.BLK)) break
    key <- tolower(sub("\\.pdf$", "", basename(d$document[i]), ignore.case = TRUE))
    b <- .BLK[.BLK$key == key & .BLK$page == as.character(d$page[i]), , drop = FALSE]
    for (j in seq_len(nrow(b))) {
      vv <- format(as.numeric(v), big.mark = ",", scientific = FALSE, trim = TRUE)
      pos <- regexpr(vv, b$text[j], fixed = TRUE); if (pos < 1) pos <- regexpr(v, b$text[j], fixed = TRUE)
      if (pos > 0) return(paste0("\"", substr(.sentence_at(b$text[j], pos, attr(pos, "match.length")), 1, 300), "\" (PDF p. ", b$page[j], ")"))
    }
  }
  paste0("baseline ", d$baseline[i], ", target ", d$target[i], ": not found as printed on PDF p. ", d$page[i])
}, character(1))

# int-s2-v2.10: a bare '%' takes what the statement says it is a percentage of
.pct_of <- function(s) {
  m <- regmatches(s, regexpr("[0-9][0-9.,]*\\s?%\\s+of\\s+(the\\s+)?[A-Za-z][A-Za-z -]{2,40}?(?=\\s(would|were|was|had|have|who|that|in|are|is|reported|experienced|received)\\b|[,.;(:]|$)", s, perl = TRUE))
  if (!length(m)) return("")
  paste0("% of ", trimws(sub("^.*?%\\s+of\\s+(the\\s+)?", "", m, perl = TRUE)))
}
.np <- 0L
for (i in which(nzchar(d$result_id) & trimws(d$unit_stated) %in% c("%", "percent"))) { u <- .pct_of(.stated_model[i]); if (nzchar(u)) { d$unit_stated[i] <- u; if ("result_unit" %in% names(d)) d$result_unit[i] <- u; .np <- .np + 1L } }
cat("  units: ", .np, " bare '%' unit(s) completed from the statement\n", sep = "")
.ur <- vapply(seq_len(nrow(d)), function(i) if (nzchar(d$result_id[i])) .unreadable(d$result_stated[i], d$unit_stated[i]) else "", character(1))
for (i in which(nzchar(.ur))) d$result_notes[i] <- squash(paste0(d$result_notes[i], " To check, readability: ", .ur[i], "."))
cat("  readability: ", sum(nzchar(.ur)), " of ", sum(nzchar(d$result_id)), " result statement(s) flagged for the reviewer\n", sep = "")
.fa <- vapply(seq_len(nrow(d)), function(i) if (nzchar(d$result_id[i]) && d$result_stated[i] != d$result_quote[i]) .faithful(d$result_stated[i], d$result_quote[i], d$value[i], d$baseline[i], d$target[i], d$year[i], d$metric_stated[i]) else "", character(1))
for (i in which(nzchar(.fa))) d$result_notes[i] <- squash(paste0(d$result_notes[i], " To check, faithfulness: ", .fa[i], "."))
cat("  faithfulness: ", .n_replaced, " statement(s) replaced by a sentence built from the checked fields; ", sum(nzchar(.fa)), " row(s) still flagged\n", sep = "")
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
# int-s2-v2.20 (24 Nov 2026, "all pages in sources are wrong"): every quote is cited at the page that prints it, with the
# printed page number when the page has one (00_shared/page_locator.R); the template page fields follow
source(file.path(REPO, "R", "00_shared", "page_locator.R"))
out <- pl_fix_frame(out, SOURCE_COLS,
                    list(intervention_pages = "intervention_stated_source", result_pages = "result_source", GESI_pages = "GESI_source"),
                    function(i) out$document[i])
# int-s2-v2.21: a quote of a source cell that is not printed in the document is replaced by a marker
local({
  n <- 0L
  for (cc in SOURCE_COLS) for (i in seq_len(nrow(out))) {
    r <- qg_source(out[[cc]][i], out$document[i])
    if (!identical(r$text, out[[cc]][i])) out[[cc]][i] <<- r$text
    n <- n + r$removed
  }
  cat("  quotes only: ", n, " source quote(s) not printed in the document replaced by a marker
", sep = "")
})

stamp <- paste0(MODEL_TAG, "_", format(Sys.time(), "%Y%m%d_%H%M"))
dir.create(INT_DIR, recursive = TRUE, showWarnings = FALSE)
f <- file.path(INT_DIR, paste0("interventions_harmonized_", stamp, ".csv"))
write_csv(out, f, na = "")
cat("\nwritten:", f, "(", nrow(out), "rows,", length(unique(out$intervention_id[out$intervention_id != "project-level"])),
    "interventions,", sum(nzchar(out$result_id)), "results )\n")
# ------------------------------ location_count of the general sheet ------
# Decision of 17 Nov 2026 (Lolita): location_count is filled from THIS sheet,
# so the count and the coded locations cannot contradict each other. Only the
# lowest level counts. Readme (decision of 19 Nov 2026): every place where an intervention was implemented,
# with or without a result (before: only the places that carry at least one result), taken at the
# finest tier present (local places; else large areas such as regions or
# basins). The country code and the larger areas around the counted places are
# coded but not counted. When the document names no place below the country,
# the number it states is kept (41 kebeles, not named) and the notes say so;
# with no number either, the count stays empty (readme: blank if not stated).
loc_types <- c(setNames(REG$location_type, REG$location_id),
               if (length(proposals)) { pp <- do.call(rbind, unname(proposals)); setNames(pp$location_type, pp$location_id) },
               if (nrow(PREV) && "location_type" %in% names(PREV)) setNames(PREV$location_type, PREV$location_id))
loc_tier <- function(t) ifelse(t == "country", 0L,
  ifelse(t %in% c("region/province", "watershed/river basin", "agro-ecological zone"), 1L,
  ifelse(t %in% c("district/department", "commune/sub-county", "city/town", "village", "site (farm, school, facility)",
                  "irrigation scheme/perimeter", "sub-commune unit", "chiefdom/traditional authority area",
                  "protected area/forest", "other natural feature", "other", ""), 2L, NA_integer_)))   # int-s2-v2.3: a forest, a park, a lake or a named place of unstated type is a site
loc_names <- c(setNames(REG$location_name, REG$location_id),
               if (length(proposals)) { pp <- do.call(rbind, unname(proposals)); setNames(pp$location_name, pp$location_id) },
               if (nrow(PREV) && "location_name" %in% names(PREV)) setNames(PREV$location_name, PREV$location_id))
# int-s2-v2.3: a place that is only the subject of a study, a plan or a proposal does not count
.study_row <- d$unit_std %in% c("", "number") &
  grepl("\\b(proposals?|feasibility stud(y|ies)|master ?plans?|strateg(y|ies)|assessments?|stud(y|ies)|reports?|flagship)\\b", tolower(paste(d$metric_stated, d$result_stated)), perl = TRUE)
# int-s2-v2.11: an intervention without a result whose only work is a study, a plan or a proposal does not give places
.study_iv <- !has_res & grepl("\\b(feasibility stud(y|ies)|master ?plans?|strateg(y|ies)|assessments?|stud(y|ies)|proposals?|flagship)\\b", tolower(d$intervention_stated), perl = TRUE) &
  !grepl("\\b(construct|built|build|rehabilit|install|distribut|plant|train|pilot|equip|restor|irrigat|nurser|demonstrat)", tolower(d$intervention_stated), perl = TRUE)
.fine_level <- "(project\\s+)?(sites?|villages?|communit(y|ies)|kebeles?|wards?|localit(y|ies)|schemes?|perimeters?|farms?|schools?|douars?|hamlets?)"
if (!"location_count_model" %in% names(gen)) gen$location_count_model <- gen$location_count
for (cn in c("location_count_estimated", "location_notes", "location_count_source")) if (!cn %in% names(gen)) gen[[cn]] <- ""
for (gi in seq_len(nrow(gen))) {
  pc <- gen$project_code[gi]
  k <- which(d$project_code == pc & nzchar(d$location) & !.study_row & !.study_iv)   # int-s2-v2.11: every intervention place, with or without a result (readme)
  codes <- unique(unlist(strsplit(d$location[k], "\\s*;\\s*")))
  codes <- codes[nzchar(codes) & !tolower(codes) %in% c("unspecified", "not reported", "n/a")]
  ty <- unname(loc_types[codes]); ty[is.na(ty)] <- ""
  .nmall <- unname(loc_names[codes]); .nmall[is.na(.nmall)] <- codes[is.na(.nmall)]
  for (u in which(!nzchar(ty))) { hit <- which(nzchar(ty) & vapply(.nmall, function(z) same_place(z, .nmall[u]), logical(1))); if (length(hit)) ty[u] <- ty[hit[1]] }   # int-s2-v2.14
  tr <- loc_tier(ty)
  kinds <- function(sel) { tb <- table(ty[sel]); paste(sprintf("%d %s", as.integer(tb), names(tb)), collapse = ", ") }
  model_n <- suppressWarnings(as.integer(gen$location_count_model[gi]))
  if (any(!is.na(tr) & tr >= 1)) {
    top <- max(tr, na.rm = TRUE); sel <- !is.na(tr) & tr == top
    # the main level: the kind of place that carries the most results (districts in a project reported by district);
    # a single road, school or unnamed kind of place inside them is coded and not counted
    # int-s2-v2.20: only when districts are among them (Malawi: districts, and roads and schools inside them). Without
    # a district level, communes, villages, perimeters and sites are all local places and all count (Morocco).
    if (top == 2L && length(unique(ty[sel])) > 1 && any(ty[sel] == "district/department")) {
      nres <- vapply(codes, function(cd) sum(vapply(strsplit(d$location[k], "\\s*;\\s*"), function(z) cd %in% z, logical(1))), numeric(1))
      w <- tapply(nres[sel], ty[sel], sum); nplace <- table(ty[sel])
      if (any(names(w) != "other")) w <- w[names(w) != "other"]   # int-s2-v2.20: places of unstated type and roads are not the main level (Malawi)
      main <- names(w)[order(-w, -as.integer(nplace[names(w)]))][1]
      sel <- sel & ty == main
    }
    nm <- unname(loc_names[codes[sel]]); nm[is.na(nm)] <- codes[sel][is.na(nm)]
    n_sel <- n_distinct_places(nm)                       # the same place under two spellings counts once
    basis <- if ("location_count_basis" %in% names(gen)) gen$location_count_basis[gi] else ""
    basis_n <- gsub("\\(\\s*(\\d+)\\s*\\)", "\\1", basis)   # int-s2-v2.20: "Five (5) regions" states 5 regions (Gambia)
    finer <- !is.na(model_n) && model_n > n_sel && top == 2L && !any(ty[sel] %in% c("village", "site (farm, school, facility)", "irrigation scheme/perimeter", "sub-commune unit")) &&
      grepl(paste0("\\b", model_n, "\\s+", .fine_level, "\\b"), basis_n, ignore.case = TRUE, perl = TRUE)
    # int-s2-v2.12: a stated number of places at any level, larger than the number of places named, is the count;
    # the named places are then only part of them and are listed in the notes (Zambia: 14 districts, 6 sites named)
    stated_more <- !finer && !is.na(model_n) && model_n > n_sel &&
      grepl(paste0("\\b", model_n, "\\s+(", .fine_level, "|districts?|count(y|ies)|regions?|provinces?|woredas?|communes?|municipalit(y|ies)|zones?|chiefdoms?|forest reserves?|landscapes?|watersheds?)\\b"), basis_n, ignore.case = TRUE, perl = TRUE)
    if (stated_more) {
      gen$location_count[gi] <- as.character(model_n)
      lead <- paste0("Location count: ", model_n, ", the number of places the document states for the project; it names only ", n_sel,
                     " of them or places of another level, coded on the intervention sheet and not counted: ",
                     paste(unique(unname(loc_names[codes[!is.na(tr) & tr >= 1]])), collapse = "; "), ".")
      gen$location_count_source[gi] <- basis
    } else if (finer) {
      # the document states a number for a level finer than the places it names (21 sites in 3 districts)
      gen$location_count[gi] <- as.character(model_n)
      lead <- paste0("Location count: ", model_n, ", the number the document states for its lowest level; those places are not named. Coded but not counted: ", kinds(rep(TRUE, length(ty))), ".")
      gen$location_count_source[gi] <- basis   # the model's quote of the stated number
    } else {
      gen$location_count[gi] <- as.character(n_sel)
      lead <- paste0("Location count: ", n_sel, ", the lowest level of the places where interventions were implemented (", kinds(sel), ").",
                     if (n_sel < sum(sel)) paste0(" ", sum(sel) - n_sel, " code(s) are another spelling of a place already counted.") else "",
                     if (any(!sel)) paste0(" Coded but not counted: ", kinds(!sel), ".") else "",
                     # int-s2-v2.16 (run 17): the model's count is not a number the document gives (Rwanda: 10 = plan lakes and proposal districts)
                     if (!is.na(model_n) && model_n != n_sel) paste0(" The main pass counted ", model_n, " (", substr(squash(basis), 1, 140), "); not used, because it does not follow the places where interventions were implemented.") else "",
                     # int-s2-v2.20: a count resting on one place of a lower level than the others is flagged for review
                     if (n_sel == 1 && sum(!is.na(tr) & tr == 1) >= 2) paste0(" To check: the count rests on one place (", paste(unique(nm), collapse = "; "),
                       ") of a lower level than the other places coded (", paste(unique(unname(loc_names[codes[!is.na(tr) & tr == 1]])), collapse = "; "), ").") else "")
      gen$location_count_source[gi] <- paste0("Counted (", n_sel, "): ", .places_quoted(unique(d$document[k]), nm))
    }
    if (!nzchar(gen$location_count_estimated[gi])) gen$location_count_estimated[gi] <- "no"
  } else if (!is.na(model_n) && model_n > 1) {
    gen$location_count[gi] <- as.character(model_n)
    lead <- paste0("Location count: ", model_n, ", the number the document states; the places are not named, so only the country is coded on the intervention sheet.")
    if ("location_count_basis" %in% names(gen)) gen$location_count_source[gi] <- gen$location_count_basis[gi]
  } else {
    gen$location_count[gi] <- ""; gen$location_count_estimated[gi] <- ""
    lead <- "Location count: left empty. The document names no place below the country and states no number of locations."
  }
  gen$location_notes[gi] <- paste0(lead, " || ", sub("^Location count:.*? \\|\\| ", "", gen$location_notes[gi]))
}
if ("location_count_source" %in% names(gen))   # int-s2-v2.20: the pages of the location quotes, as above
  gen <- pl_fix_frame(gen, "location_count_source", list(),
                      function(i) { ds <- trimws(strsplit(paste(gen$documents[i] %||% "", gen$main_document[i] %||% "", sep = ";"), ";")[[1]]); unique(ds[nzchar(ds)]) })
  for (i in seq_len(nrow(gen))) { ds <- trimws(strsplit(paste(gen$documents[i] %||% "", gen$main_document[i] %||% "", sep = ";"), ";")[[1]])
    gen$location_count_source[i] <- qg_source(gen$location_count_source[i], unique(ds[nzchar(ds)]))$text }   # int-s2-v2.21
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
    prop <- rbind(old[!key(old) %in% key(prop), , drop = FALSE], prop[, names(old), drop = FALSE])   # int-s2-v2.20: the latest coding of a place replaces the earlier one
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
