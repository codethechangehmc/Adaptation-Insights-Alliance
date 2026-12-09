##############################################################################
# harmonize.R - SESSION 2 for the project_data_general sheet of the
# 11 November 2026 template (54 columns, one row per PROJECT).
#
# Reads the verbatim output of R/05_extract/extract_verbatim.R
# (session1_*.csv, one row per document) and writes harmonized_<stamp>.csv:
#   * the 54 template columns, in the template's order, with the template's
#     conventions: 'not reported' where the document is silent, 'unclear' where
#     it is ambiguous, multiple values joined by '; ', years kept and flagged
#     outside 2015-2025, numbers as plain digits;
#   * beside each extracted field a <field>_source column with the document's
#     own words and page ("quote" (p. N) [fact-check verdict]), so every value
#     has its trail back to the document;
#   * diagnostics after that (project_key, documents, flags).
#
# Coded fields: rule first (the document's wording decides where it can), then
# ONE batched model call per field for what the rules leave open, against the
# template's options and the definitions and synonyms of
# 01_Protocol/grey_lit_control_vocab.xlsx. A value outside the list becomes
# 'other' and its wording goes to extraction_notes (template: "use 'other' if
# none fits"). Actor names become actor CODES from the actor_codes register;
# an organisation not in the register is proposed (GLO / CON / REG / ISO3 +
# next number) in proposed_new_actors.csv, never invented.
#
# The project, not the document, is the unit (template step 1): documents of
# one project (same project_code_hint) make one row. The main document is the
# completion report or final evaluation, else the latest; a field it leaves
# empty is taken from another document of the project and the note says so.
# The other documents become reference_link_2..4.
#
# Usage:
#   Rscript R/06_harmonise/harmonize.R                 # newest session1_*.csv
#   Rscript R/06_harmonise/harmonize.R outputs/extraction/session1_x.csv
#   HARMONIZE_DRY=1  -> no model call: rules and the decision cache only
#   FIRST_PROJECT_NO=12 -> project codes start at P0012 (default P0001)
##############################################################################

suppressPackageStartupMessages({
  library(ellmer); library(readr); library(dplyr); library(jsonlite)
})

MODEL <- Sys.getenv("HARMONIZE_MODEL", "gpt-6.1-terra")
REASONING_EFFORT <- Sys.getenv("REASONING_EFFORT", "medium")   # set in every call (9 Dec 2026): gpt-5-mini and gpt-5 were retired on 11 Dec 2026, and newer models do not all default to medium
PROMPT_VERSION <- "s2-v1.12"   # v1.12 (25 Nov 2026, Lolita: "I want quote only"): rationale and GESI_project are the document's words, and every source quote is printed in the document (00_shared/quote_gate.R). v1.11 (24 Nov 2026, study of places; built on v1.9, the version of run 18; v1.10 was the run 19 version, not adopted): the scale reads the intervention places through the place rules of 00_shared/place_rules.R (a plan or proposal about places works at country level; level words, phrases and organisations are not places; the country in another form or in words is the country). v1.9 (20 Nov 2026, review of run 18): rationale judged passage by passage (achievements, lessons, findings, aims, approach and repeats removed); a disbursed amount in another currency than the budget is not entered; a date alone is an approval date when its heading says so; an ongoing project gets no closing year from another document. v1.8 (20 Nov 2026, after test run 17): the scale follows the places of the interventions (code decides multinational, all sub-national and all national; a mix is read with the interventions in view); explicit framing decided in code from the objective, the reading chooses among the other options; the approval year only from an approval date. v1.7 (20 Nov 2026, after test run 16): "Investment Project Financing" alone is not an instrument and is not mapped to investment. v1.6 (19 Nov 2026, after test run 15): project_scale judged on where most interventions take place (national work on institutions and planning is national; selected regions, islands, watersheds or sites are sub-national). v1.5 (19 Nov 2026, decision of Lolita): project_scale read from the text against the readme definitions for every project, given the countries where it implemented interventions; no automatic multinational. v1.4 (19 Nov 2026): beneficiaries (other only when no group is named, plain farmers are producers, an item naming several groups gives each); a GESI group must be named in its own item; the portion sums the shares of one mechanism. v1.3 (19 Nov 2026): a GESI approach needs an explicit cue in its own wording or quote (rule of Lolita), results for a social group set the two data options, the funding mechanism cell lists every mechanism of the portion. v1.2 (18 Nov 2026, after test run 8): the actor registry call is retried, an international body is matched by its acronym in brackets, the lead is not removed from the implementor cell by code (measured: wrong for 3 of 8 pilot projects); the prompt says when it belongs there. v1.1 (17 Nov 2026, after the pilot v2 test run): budget basis read from financing-plan labels; the lead of a World Bank or AfDB form set by the document family; proposed actor codes written into the cells; a closing date later than the document makes the project ongoing. v1.0 (16 Nov 2026): the 11 November template (54 columns, one row per project, paired source columns, 'not reported' / 'unclear', multi-value coded fields, ISO3 actor-code proposals, start year from the screening)
DRY <- nzchar(Sys.getenv("HARMONIZE_DRY"))
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (.p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"),
               file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(.p)) { readRenviron(.p); break }

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
OUT_DIR <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction"))
source(file.path(REPO, "R", "00_shared", "paths.R"))
source(file.path(REPO, "R", "00_shared", "llm_retry.R"))      # llm_try(): a failed call is tried again (19 Nov 2026)
source(file.path(REPO, "R", "00_shared", "vocab_cache.R"))

args <- commandArgs(trailingOnly = TRUE)
s1_csv <- if (length(args)) args[1] else {
  f <- list.files(OUT_DIR, pattern = "^session1_[^r].*\\.csv$", full.names = TRUE)
  f <- f[!grepl("^session1_results_", basename(f))]
  stopifnot("no session1_*.csv found - run extract_verbatim.R first" = length(f) > 0)
  f[which.max(file.mtime(f))]
}
cat("harmonizing:", s1_csv, if (DRY) "(dry: rules and decision cache only, no model call)", "\n")
# every column as text: money as doubles printed as 3.3e+07 once reached a sheet
s1 <- read.csv(s1_csv, check.names = FALSE, stringsAsFactors = FALSE, colClasses = "character")
s1[is.na(s1)] <- ""

source(file.path(REPO, "R", "00_shared", "vocab_lists.R"))     # OPT, DEFS (template lists + vocabulary)
source(file.path(REPO, "R", "00_shared", "actor_names.R"))
source(file.path(REPO, "R", "00_shared", "clean_fields.R"))
source(file.path(REPO, "R", "00_shared", "loc_rules.R"))       # det_target
source(file.path(REPO, "R", "00_shared", "place_rules.R"))     # s2-v1.11: place names for the scale (24 Nov 2026)

NR <- "not reported"
`%||%` <- function(a, b) if (is.null(a) || !length(a)) b else a
gc_chr <- function(d, col) if (col %in% names(d)) as.character(d[[col]]) else rep("", nrow(d))
squash <- function(x) trimws(gsub("\\s+", " ", as.character(x)))

# ------------------------------------------------------- the model, batched --
# texts already on the list pass through; the decision cache answers what it
# has seen; the rest go to the model in ONE call. NOT STATED leaves the cell
# empty; an answer outside the list is returned as "OTHER: <wording>".
llm_map <- function(field, texts, options, definitions = "", na_rule = "") {
  out <- texts
  idx <- which(nzchar(texts) & !texts %in% options)
  if (!length(idx)) return(out)
  cache <- vocab_cache_load(REPO, field, options)
  hit <- vapply(texts[idx], function(t) {
    k <- vocab_key(t); if (k %in% names(cache)) unname(cache[k]) else NA_character_
  }, character(1), USE.NAMES = FALSE)
  got <- !is.na(hit)
  if (any(got)) {
    h <- hit[got]; h[toupper(h) == "NOT STATED"] <- ""
    h[startsWith(h, "CANDIDATE:")] <- paste0("OTHER: ", texts[idx[got]][startsWith(h, "CANDIDATE:")])
    out[idx[got]] <- h
    cat(sprintf("  %-26s %d of %d from the decision cache\n", substr(field, 1, 26), sum(got), length(idx)))
  }
  idx <- idx[!got]
  if (!length(idx)) return(out)
  if (DRY) {
    out[idx] <- ""
    cat(sprintf("  %-26s %d left open (dry run)\n", substr(field, 1, 26), length(idx)))
    return(out)
  }
  if (length(idx) > 60) {   # batches of 60
    for (ch in split(idx, ceiling(seq_along(idx) / 60))) out[ch] <- llm_map(field, texts[ch], options, definitions, na_rule)
    return(out)
  }
  chat <- chat_openai(model = MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = paste(
    "You harmonise verbatim extracts from project evaluations into a fixed",
    "controlled vocabulary. You see only the extract, never the document.",
    "Choose the single best option.",
    if (nzchar(na_rule)) na_rule else paste(
      "If the extract does not actually state this field, answer exactly",
      "'NOT STATED'. An empty cell is correct and useful; a plausible-looking",
      "value the extract does not support is not. If the extract DOES state the",
      "field but no option fits, answer 'OTHER'."),
    "Never invent options; never force a bad fit."))
  prompt <- paste0(
    "FIELD: ", field, "\nOPTIONS: ", paste(options, collapse = "; "),
    if (nzchar(definitions)) paste0("\nDEFINITIONS: ", definitions) else "",
    "\n\nINPUT EXTRACTS (numbered):\n",
    paste0(sprintf("%d) %s", seq_along(idx), substr(texts[idx], 1, 400)), collapse = "\n"))
  spec <- type_object(mapping = type_array(items = type_object(
    i = type_integer("Input number."),
    choice = type_string("One option verbatim, 'OTHER' or 'NOT STATED'."))))
  res <- llm_try(function() chat$clone()$chat_structured(prompt, type = spec), label = field)
  if (inherits(res, "error")) { warning(field, ": ", conditionMessage(res)); res <- NULL }
  if (is.null(res)) { out[idx] <- ""; return(out) }
  m <- res$mapping
  if (is.data.frame(m)) m <- lapply(seq_len(nrow(m)), function(i) as.list(m[i, ]))
  remembered <- rep("NOT STATED", length(idx))
  out[idx] <- ""
  for (mm in m) {
    j <- suppressWarnings(as.integer(mm$i))
    if (is.na(j) || j < 1 || j > length(idx)) next
    ch <- trimws(as.character(mm$choice))
    if (identical(toupper(ch), "NOT STATED")) next
    if (!ch %in% options) {
      remembered[j] <- "CANDIDATE: other"
      out[idx[j]] <- paste0("OTHER: ", texts[idx[j]])
      next
    }
    remembered[j] <- ch; out[idx[j]] <- ch
  }
  vocab_cache_save(REPO, field, options, texts[idx], remembered)
  out
}

# several values per cell: each item mapped on its own, joined by '; '. An
# item outside the list becomes 'other' and its wording is returned in notes.
map_multi <- function(field, items_per_row, options, definitions = "", det = NULL) {
  flat <- unique(unlist(items_per_row)); flat <- flat[nzchar(flat)]
  if (!length(flat)) return(list(value = rep("", length(items_per_row)), other = rep("", length(items_per_row))))
  d <- if (is.null(det)) rep("", length(flat)) else vapply(flat, det, character(1), USE.NAMES = FALSE)
  d[!d %in% options] <- ""
  # an exact (case-insensitive) option name is its own answer
  exact <- options[match(tolower(flat), tolower(options))]
  d[!nzchar(d) & !is.na(exact)] <- exact[!nzchar(d) & !is.na(exact)]
  todo <- !nzchar(d)
  if (any(todo)) d[todo] <- llm_map(field, flat[todo], options, definitions)
  lk <- setNames(d, flat)
  value <- vapply(items_per_row, function(v) {
    v <- v[nzchar(v)]; ch <- unname(lk[v]); ch <- ch[nzchar(ch)]
    ch <- ifelse(startsWith(ch, "OTHER:"), "other", ch)
    ch <- unique(ch)
    ch <- c(setdiff(ch, "other"), intersect(ch, "other"))   # 'other' last
    paste(ch, collapse = "; ")
  }, character(1))
  other <- vapply(items_per_row, function(v) {
    v <- v[nzchar(v)]; o <- v[startsWith(unname(lk[v]), "OTHER:")]
    if (length(o)) paste0(field, " 'other': ", paste(o, collapse = "; ")) else ""
  }, character(1))
  list(value = value, other = other)
}
split_items <- function(x) lapply(as.character(x), function(s) {
  s <- trimws(strsplit(s, "\\s*;\\s*")[[1]]); s[nzchar(s)] })

# ------------------------------------------------------------ actor codes ----
areg <- actor_registry(TEMPLATE_XLSX)
# the register keeps the codes of earlier batches in actor_code_old (MALI24 ->
# MLI24); a code remembered or listed under its old form is read as the new one
OLD2NEW <- local({
  a <- openxlsx::read.xlsx(TEMPLATE_XLSX, sheet = SHEET_ACTORS)
  a[is.na(a)] <- ""
  k <- nzchar(a$actor_code_old) & nzchar(a$actor_code)
  setNames(trimws(a$actor_code[k]), trimws(a$actor_code_old[k]))
})
new_code <- function(cd) ifelse(cd %in% names(OLD2NEW), unname(OLD2NEW[cd]), cd)
ASYN <- local({
  f <- file.path(REPO, "catalogues", "actor_synonyms.csv")
  if (!file.exists(f)) return(NULL)
  d <- read_csv_utf8(f)
  if (!nrow(d)) NULL else { d$actor_code <- new_code(d$actor_code); d }
})
AIDX <- actor_index(areg, ASYN)
CIDX <- actor_country_index(areg)
cat("  actors                     register", nrow(areg), "| synonyms", if (is.null(ASYN)) 0 else nrow(ASYN), "\n")

# the scale prefix of a NEW actor (template actor code procedure, step 2):
# GLO global, CON continental Africa, REG regional or other groupings, else the
# ISO3 code of the country of the actor's headquarters
iso3_of <- function(country) {
  if (!nzchar(country)) return("")
  v <- suppressWarnings(countrycode::countrycode(country, "country.name", "iso3c"))
  if (is.na(v)) "" else v
}
resolve_actors <- function(all_names, context = NULL) {
  uniq <- unique(trimws(unlist(strsplit(all_names[nzchar(all_names)], ";\\s*"))))
  uniq <- uniq[nzchar(uniq)]
  if (!length(uniq)) return(setNames(character(0), character(0)))
  ctx_of <- function(u) if (!is.null(context) && u %in% names(context)) context[[u]] else ""
  map <- setNames(vapply(uniq, function(u) {
    cd <- match_actor_det(u, AIDX)$code
    # s2-v1.9 (run 18, Comoros: "DGEF" matched the Burkina Faso DGEF, BFA88, by its acronym): a match to a national body
    # of a country the document never names is not kept; the name goes on to the country match and the proposals
    if (!is.na(cd)) { .k <- match(cd, CIDX$code)
      if (!is.na(.k) && nzchar(CIDX$tail[.k]) && nzchar(ctx_of(u)) && !actor_in_context(CIDX$tail[.k], ctx_of(u), CIDX$traps)) cd <- NA_character_ }
    if (is.na(cd)) {                                   # s2-v1.2: an international body named with its acronym in brackets
      ac <- regmatches(u, regexpr("[(][A-Z][A-Za-z&-]{1,9}[)]", u)); ac <- if (length(ac)) gsub("[()]", "", ac) else ""
      if (nzchar(ac)) { k <- which(toupper(areg$acro) == toupper(ac) & grepl("^(GLO|CON|REG)", areg$code)); if (length(k) == 1) cd <- areg$code[k] }
    }
    if (is.na(cd)) cd <- match_actor_country(u, ctx_of(u), CIDX)
    cd
  }, character(1)), uniq)
  pending <- names(map)[is.na(map)]
  acache <- if (identical(tolower(Sys.getenv("ACTOR_CACHE")), "off"))
    setNames(character(0), character(0)) else vocab_cache_load(REPO, "actor_match", "registry")
  if (length(pending) && length(acache)) {
    hit <- vapply(pending, function(p) {
      k <- vocab_key(p); if (!k %in% names(acache)) return("")
      cd <- new_code(unname(acache[[k]])); if (cd %in% areg$code) cd else ""
    }, character(1), USE.NAMES = FALSE)
    if (any(nzchar(hit))) {
      map[pending[nzchar(hit)]] <- hit[nzchar(hit)]
      cat("  actors                    ", sum(nzchar(hit)), "matched from the decision cache\n")
      pending <- pending[!nzchar(hit)]
    }
  }
  newinfo <- list()
  if (length(pending) && !DRY) {
    cand_rows <- lapply(pending, function(p) {
      cc <- actor_candidates(p, AIDX)
      keep <- cc$rows %in% actor_drop_foreign(cc$rows, ctx_of(p), CIDX)
      list(rows = cc$rows[keep], via = cc$via[keep])
    })
    cand_codes <- lapply(cand_rows, function(cc) areg$code[cc$rows])
    lines <- vapply(seq_along(pending), function(i) {
      cand <- cand_rows[[i]]$rows; ctx <- ctx_of(pending[i])
      paste0(i, ") '", pending[i], "'", if (nzchar(ctx)) paste0(" [document covers: ", substr(ctx, 1, 120), "]") else "",
             " -> candidates: ", if (length(cand)) paste0(areg$code[cand], "=", areg$name[cand],
               ifelse(nzchar(areg$acro[cand]), paste0(" [", areg$acro[cand], "]"), ""), collapse = "; ") else "(none)")
    }, character(1))
    chat <- chat_openai(model = MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = paste(
      "You match organisation names from evaluation documents to a registry.",
      "Pick the candidate code ONLY if it is CLEARLY the same organisation",
      "(renames/acronyms count). An acronym matches only the candidate's actual",
      "acronym or name initials. A department, global practice, division or",
      "regional unit is not an organisation - answer 'NEW'. A national ministry,",
      "agency or government belongs to the country the document covers: the same",
      "ministry of ANOTHER country is NOT a match. When in ANY doubt, answer 'NEW'",
      "and describe the organisation so a registry entry can be prepared.",
      "Never guess codes."))
    spec <- type_object(mapping = type_array(items = type_object(
      i = type_integer(), code = type_string("Registry code or 'NEW'."),
      scale = type_enum(values = c("global", "continental", "regional", "national", "unknown"),
        description = "For NEW actors: global; continental = Africa-wide; regional = a regional or other grouping (e.g. ECOWAS, a river basin body, the EU); national; unknown."),
      country = type_string("For NEW national actors: the country of the headquarters, e.g. 'Rwanda'. Empty otherwise."),
      acronym = type_string("The organisation's acronym if commonly used, else empty."),
      actor_type = type_enum(values = OPT$actor_type, description = "For NEW actors: the type of organisation."))))
    res <- llm_try(function() chat$clone()$chat_structured(paste0("ORGANISATIONS AND CANDIDATES:\n", paste(lines, collapse = "\n")),
                                         type = spec), label = "actors")
    if (inherits(res, "error")) res <- NULL
    for (.try in 1:2) if (is.null(res)) {              # s2-v1.2: one failed call left 14 actors without a code (test run 8)
      Sys.sleep(5)
      res <- tryCatch(chat$chat_structured(paste(c("ORGANISATIONS AND CANDIDATES:", lines), collapse = intToUtf8(10)), type = spec), error = function(e) NULL)
    }
    if (is.null(res)) cat("  actors                     WARNING: the registry call failed three times; new actors are proposed without a code", intToUtf8(10))
    if (!is.null(res)) {
      m <- res$mapping
      if (is.data.frame(m)) m <- lapply(seq_len(nrow(m)), function(i) as.list(m[i, ]))
      for (mm in m) {
        j <- suppressWarnings(as.integer(mm$i))
        if (is.na(j) || j < 1 || j > length(pending)) next
        cd <- as.character(mm$code)
        if (cd %in% cand_codes[[j]]) map[pending[j]] <- cd else newinfo[[pending[j]]] <- mm
      }
      settled <- pending[!is.na(map[pending])]
      if (length(settled)) vocab_cache_save(REPO, "actor_match", "registry", settled, unname(map[settled]))
    }
  }
  new <- names(map)[is.na(map)]
  if (length(new) && !DRY) {
    prefix_of <- function(code) gsub("[0-9]+$", "", code)
    next_code <- local({
      prev <- unlist(lapply(c(file.path(OUT_DIR, "proposed_new_actors.csv"),
                              file.path(VOCAB_DIR, "proposed_new_actors.csv")), function(f) {
        if (!file.exists(f)) return(character(0))
        d <- tryCatch(read.csv(f, stringsAsFactors = FALSE), error = function(e) NULL)
        if (is.null(d) || !"suggested_code" %in% names(d)) character(0) else as.character(d$suggested_code)
      }))
      known <- c(areg$code, prev[nzchar(prev) & !is.na(prev)])
      counter <- list()
      function(prefix) {
        if (is.null(counter[[prefix]])) {
          n <- suppressWarnings(as.integer(sub("^[A-Za-z]+", "", known[prefix_of(known) == prefix])))
          counter[[prefix]] <<- if (length(n) && any(!is.na(n))) max(n, na.rm = TRUE) else 0
        }
        counter[[prefix]] <<- counter[[prefix]] + 1
        paste0(prefix, counter[[prefix]])
      }
    })
    rows <- lapply(new, function(nm) {
      inf <- newinfo[[nm]]
      scale <- if (!is.null(inf)) as.character(inf$scale) else "unknown"
      pre <- switch(scale, global = "GLO", continental = "CON", regional = "REG",
                    national = iso3_of(as.character(inf$country %||% "")), "")
      data.frame(date = format(Sys.Date()), actor_name = actor_tidy_proposal(nm),
        actor_acronym = if (!is.null(inf)) as.character(inf$acronym %||% "") else "",
        suggested_scale = scale,
        suggested_country = if (!is.null(inf)) as.character(inf$country %||% "") else "",
        suggested_code = if (nzchar(pre)) next_code(pre) else "",
        suggested_actor_type = if (!is.null(inf)) as.character(inf$actor_type %||% "") else "",
        status = if (nzchar(pre)) "REVIEW: confirm or edit, add the row to actor_codes, then re-run harmonize"
                 else "REVIEW: no code suggested (scale or country unknown); pick one, add the row, re-run harmonize",
        stringsAsFactors = FALSE)
    })
    nn <- do.call(rbind, rows)
    nn <- nn[!duplicated(actor_fold(nn$actor_name)), , drop = FALSE]
    path <- file.path(OUT_DIR, "proposed_new_actors.csv")
    if (file.exists(path)) {
      seen <- tryCatch(read.csv(path, stringsAsFactors = FALSE)$actor_name, error = function(e) character(0))
      nn <- nn[!actor_fold(nn$actor_name) %in% actor_fold(seen), , drop = FALSE]
    }
    if (nrow(nn)) write.table(nn, path, sep = ",", row.names = FALSE,
                              append = file.exists(path), col.names = !file.exists(path))
  }
  map[is.na(map)] <- paste0("NEW: ", names(map)[is.na(map)])
  map
}
codes_for <- function(x, map) {
  if (!nzchar(x)) return("")
  parts <- trimws(unlist(strsplit(x, ";\\s*"))); parts <- parts[nzchar(parts)]
  paste(unique(unname(map[parts])), collapse = "; ")
}

# -------------------------------------------------- deterministic first maps --
DOC_TYPE_RULES <- c(
  "implementation completion|project completion|completion report|rapport d.ach.vement|\\bpcr\\b|\\bicr\\b" = "completion report",
  "mid.?term|interim evaluation|revue . mi.parcours|examen . mi.parcours" = "mid-term evaluation",
  "terminal evaluation|final evaluation|final independent evaluation|performance evaluation|ppar|evaluation finale|\\bicr review" = "final/terminal evaluation",
  "impact (assessment|evaluation)" = "impact evaluation",
  "implementation status|progress report|annual (performance )?report|\\bisr\\b|\\bipr\\b|\\bppr\\b|\\bapr\\b|rapport d.activit" = "progress/monitoring report",
  "portfolio|thematic evaluation|programme evaluation|program evaluation|independent evaluation office|evaluation of .*programs" = "thematic/portfolio evaluation or review",
  "synthesis" = "synthesis report",
  "case study|learning brief|practice note" = "case study/learning brief/practice note")
map_doctype_det <- function(d) {
  k <- tolower(d)
  for (rx in names(DOC_TYPE_RULES)) if (grepl(rx, k)) return(unname(DOC_TYPE_RULES[rx]))
  ""
}
# funding mechanism, every instrument named (template: multiple allowed)
map_funding_det <- function(instr, funders = "") {
  k <- gsub("investment project financing", "", tolower(instr))
  f <- tolower(funders)
  has <- c(loan = grepl("\\bcredits?\\b|\\bloans?\\b|\\bpr[eê]t", k),
           grant = grepl("\\bgrants?\\b|\\bdon\\b|subvention|ldcf|sccf", k) ||
                   (grepl("gef trust fund|global environment facility|adaptation fund|green climate fund|\\bgcf\\b|gafsp|\\bldcf|\\bsccf", paste(k, f)) &&
                    !grepl("credit|loan", k)),
           investment = grepl("equity|\\bbonds?\\b|guarantee", k),
           other = grepl("in.?kind|counterpart|contrepartie|national budget|government contribution|beneficiar(y|ies) contribution|insurance", k))
  paste(names(has)[has], collapse = "; ")
}
# the basis of the budget figure, from the label the document puts on it
map_budget_basis <- function(label) {
  k <- tolower(label)
  if (!nzchar(trimws(k))) return("")
  if (grepl("actual|final|at closing|at completion|realised|realized|r[ée]el|effective cost", k)) return("actual/final")
  if (grepl("apprais|approv|commit|original|signed|board|financing agreement|allocated|grant amount|credit amount|loan amount", k)) return("approved/committed")
  if (grepl("planned|proposed|indicative|estimated|concept|budget prévisionnel|prevision", k)) return("planned/proposed")
  if (grepl("revised|restructur", k)) return("approved/committed")
  # the label of a financing plan or of the project's total cost at design:
  # budget_total is by definition the planned total, so these are the approved
  # amount (pilot v2 test run: 7 of 8 projects came out 'unclear')
  if (grepl(paste0("total project cost|project cost|project funding|project financing|total (project )?budget|",
                   "financing plan|total financing|co-?financing|total cost|co.t total|montant total|financement"), k))
    return("approved/committed")
  ""
}
# a date as documents print it -> Date, or NA. Used to tell a closing that is
# still ahead of the document from one that has happened.
parse_doc_date <- function(x) {
  x <- tolower(trimws(as.character(x %||% "")))
  if (!nzchar(x)) return(as.Date(NA))
  mon <- c(jan = 1, feb = 2, mar = 3, apr = 4, may = 5, jun = 6, jul = 7, aug = 8, sep = 9, oct = 10, nov = 11, dec = 12,
           janv = 1, fev = 2, "f\u00e9v" = 2, avr = 4, mai = 5, juin = 6, juil = 7, aout = 8, "ao\u00fbt" = 8, "d\u00e9c" = 12)
  mk <- function(y, m, d) suppressWarnings(as.Date(sprintf("%04d-%02d-%02d", as.integer(y), as.integer(m), as.integer(d))))
  m <- regmatches(x, regexec("([0-9]{1,2})[/.-]([0-9]{1,2})[/.-]((19|20)[0-9]{2})", x))[[1]]
  if (length(m)) { a <- as.integer(m[2]); b <- as.integer(m[3])
    return(if (a > 12) mk(m[4], b, a) else if (b > 12) mk(m[4], a, b) else mk(m[4], b, a)) }   # day first unless impossible
  m <- regmatches(x, regexec("([0-9]{1,2})(st|nd|rd|th)?[ -]+([a-z\u00e9\u00fb]{3,9})[a-z.]*,?[ -]+((19|20)[0-9]{2})", x))[[1]]
  if (length(m) && !is.na(mon[substr(m[4], 1, 3)])) return(mk(m[5], mon[substr(m[4], 1, 3)], m[2]))
  m <- regmatches(x, regexec("([a-z\u00e9\u00fb]{3,9})[a-z.]* +([0-9]{1,2}),? +((19|20)[0-9]{2})", x))[[1]]
  if (length(m) && !is.na(mon[substr(m[2], 1, 3)])) return(mk(m[4], mon[substr(m[2], 1, 3)], m[3]))
  m <- regmatches(x, regexec("([a-z\u00e9\u00fb]{3,9})[a-z.]*,? +((19|20)[0-9]{2})", x))[[1]]
  if (length(m) && !is.na(mon[substr(m[2], 1, 3)])) return(mk(m[3], mon[substr(m[2], 1, 3)], 28))
  as.Date(NA)
}
# currency to ISO 4217, with the AfDB unit of account and the SDR
map_currency <- function(cur, iso3s) {
  k <- toupper(gsub("[^A-Za-z$€]", "", cur))
  if (!nzchar(k)) return("")
  if (k %in% OPT$currency) return(k)
  if (k %in% c("UA", "UC", "UAC")) return("XUA")
  if (k %in% c("SDR", "DTS", "DTSS")) return("XDR")
  if (k %in% c("US$", "$", "US", "USDOLLARS", "DOLLARS", "USDOLLAR")) return("USD")
  if (k %in% c("€", "EURO", "EUROS")) return("EUR")
  if (k %in% c("CFAF", "FCFA", "CFA", "XOFCFA")) {
    west <- c("BEN", "BFA", "CIV", "GNB", "MLI", "NER", "SEN", "TGO")
    central <- c("CMR", "CAF", "TCD", "COG", "GNQ", "GAB")
    if (any(iso3s %in% west) && !any(iso3s %in% central)) return("XOF")
    if (any(iso3s %in% central) && !any(iso3s %in% west)) return("XAF")
    return("unclear")
  }
  "unclear"
}
# project status from the document's own statement, else from what the
# document is (a completion report or final evaluation is written at closing)
map_status <- function(stated, doctype, closure) {
  k <- tolower(stated)
  if (grepl("closed|closing date|completed|completion|achev|clôtur|ended|terminated", k)) return("completed")
  if (grepl("ongoing|on-going|under implementation|still being implemented|en cours|mid.?term|to date|remaining activities", k)) return("ongoing")
  # 17 Nov 2026: a mid-term document describes a running project even when a
  # (planned) closing year came through, so the document type is asked first
  if (doctype %in% c("mid-term evaluation", "progress/monitoring report")) return("ongoing")
  if (nzchar(closure)) return("completed")
  if (doctype %in% c("completion report", "final/terminal evaluation")) return("completed")
  "unclear"
}
iso3_list <- function(countries) {
  v <- trimws(strsplit(countries, "\\s*;\\s*")[[1]]); v <- v[nzchar(v)]
  if (!length(v)) return(character(0))
  iso <- suppressWarnings(countrycode::countrycode(v, "country.name", "iso3c"))
  unique(iso[!is.na(iso)])
}

# ---------------------------------------------- start year from screening ---
# screening v2 (16 Nov 2026) holds the project start for every document it
# judged, with its evidence; a person's confirmation wins over the finder
PSY <- local({
  f <- file.path(SCREEN_PIPE, "decisions", "project_start_years.csv")
  if (!file.exists(f)) return(NULL)
  d <- read.csv(f, stringsAsFactors = FALSE, colClasses = "character"); d[is.na(d)] <- ""; d
})
screen_start <- function(doc) {
  if (is.null(PSY)) return(list(year = "", src = ""))
  m <- PSY[PSY$filename == doc, , drop = FALSE]
  if (!nrow(m)) return(list(year = "", src = ""))
  y <- if (grepl("^[0-9]{4}$", m$start_year_confirmed[1])) m$start_year_confirmed[1] else m$project_start_year[1]
  if (!grepl("^[0-9]{4}$", y)) return(list(year = "", src = ""))
  ev <- if (grepl("^[0-9]{4}$", m$start_year_confirmed[1])) m$confirmed_by[1] else m$start_evidence[1]
  list(year = y, src = paste0("screening v2 (project_start_years.csv): ", substr(squash(ev), 1, 300)))
}

# ------------------------------------------------------- per-document pass ---
h <- s1
g <- function(col) gc_chr(h, col)
notes <- vector("list", nrow(h)); for (i in seq_len(nrow(h))) notes[[i]] <- character(0)
note <- function(i, msg) if (nzchar(msg)) notes[[i]] <<- c(notes[[i]], msg)

# The lead of a World Bank ICR is the World Bank and of an AfDB PCR the African
# Development Bank: the form says so by being theirs. The model sometimes
# names the borrower's ministry instead (Gambia PCR, pilot v2 test run), so the
# family decides and the extracted name is kept beside it.
if ("family_module" %in% names(h)) {
  .fam_lead <- c(wb_icr = "The World Bank", afdb_pcr = "African Development Bank")
  .k <- which(h$family_module %in% names(.fam_lead))
  if (length(.k)) {
    h$project_lead_name_extracted <- gc_chr(h, "project_lead_name")
    h$project_lead_name[.k] <- unname(.fam_lead[h$family_module[.k]])
  }
}
# a new actor's proposed code (readme, actor code procedure: prefix + next
# running number) goes INTO the cell, so the field is never 'unclear' only
# because the register lacks the actor
.proposed_code <- function(nm) {
  f <- file.path(OUT_DIR, "proposed_new_actors.csv")
  if (!file.exists(f)) return("")
  p <- tryCatch(read.csv(f, stringsAsFactors = FALSE), error = function(e) NULL)
  if (is.null(p) || !nrow(p) || !"suggested_code" %in% names(p)) return("")
  k <- match(actor_fold(actor_tidy_proposal(nm)), actor_fold(p$actor_name))
  cd <- if (is.na(k)) "" else as.character(p$suggested_code[k])
  if (is.na(cd)) "" else cd
}
# actors -> codes, each name with the text that says where its project is
actor_ctx <- local({
  ctx <- list()
  doc_txt <- actor_nrm(paste(g("project_title"), g("scope_stated"), g("location_notes"), g("countries_stated")))
  for (i in seq_len(nrow(h))) {
    nm <- trimws(unlist(strsplit(paste(g("project_lead_name")[i], g("funder_names")[i],
                                       g("implementor_names")[i], sep = ";"), ";\\s*")))
    for (u in nm[nzchar(nm)]) ctx[[u]] <- paste(ctx[[u]], doc_txt[i])
  }
  ctx
})
amap <- resolve_actors(c(g("project_lead_name"), g("funder_names"), g("implementor_names")), context = actor_ctx)
actor_cell <- function(names_col, i) {
  v <- codes_for(names_col[i], amap)
  new <- grepl("NEW:", v)
  if (new) note(i, paste0("actor(s) not in the register, proposed in proposed_new_actors.csv: ",
                          paste(sub("^NEW: ", "", grep("^NEW:", trimws(strsplit(v, ";")[[1]]), value = TRUE)), collapse = "; ")))
  parts <- trimws(strsplit(v, ";")[[1]])
  prop <- vapply(sub("^NEW: ", "", grep("^NEW:", parts, value = TRUE)), .proposed_code, character(1), USE.NAMES = FALSE)
  v <- paste(unique(c(grep("^NEW:", parts, value = TRUE, invert = TRUE), prop[nzchar(prop)])), collapse = "; ")
  if (!nzchar(v) && new) "unclear" else v
}
h$project_lead <- vapply(seq_len(nrow(h)), function(i) actor_cell(g("project_lead_name"), i), character(1))
h$funder       <- vapply(seq_len(nrow(h)), function(i) actor_cell(g("funder_names"), i), character(1))
h$implementor  <- vapply(seq_len(nrow(h)), function(i) actor_cell(g("implementor_names"), i), character(1))
# s2-v1.2: the lead is the agency accountable to the funder; it is not repeated as implementor when the
# document names an executing entity
h$implementor <- vapply(seq_len(nrow(h)), function(i) {
  im <- trimws(strsplit(h$implementor[i], ";")[[1]]); ld <- trimws(strsplit(h$project_lead[i], ";")[[1]])
  rest <- setdiff(im, c(ld, "unclear", ""))
  h$implementor[i]   # measured 18 Nov 2026: removing the lead was wrong for 3 of 8 pilot projects (the lead executes there); the rule is in the prompt only
}, character(1))

# identification and timing
h$project_title <- vapply(g("project_title"), clean_title, character(1), USE.NAMES = FALSE)
h$document_type <- vapply(g("document_type_stated"), map_doctype_det, character(1), USE.NAMES = FALSE)
open_dt <- !nzchar(h$document_type) & nzchar(g("document_type_stated"))
if (any(open_dt)) h$document_type[open_dt] <- llm_map("document_type", g("document_type_stated")[open_dt], OPT$document_type, DEFS$document_type)
h$document_type[startsWith(h$document_type, "OTHER:")] <- "other"
h$start_year_source <- ""
for (i in seq_len(nrow(h))) {
  ss <- screen_start(h$document[i])
  ext <- g("start_year")[i]
  if (nzchar(ss$year)) {
    if (nzchar(ext) && ext != ss$year)
      note(i, paste0("start year: the document says ", ext, " (", substr(g("start_year_quote")[i], 1, 80),
                     "); the screening's confirmed start ", ss$year, " is used"))
    h$start_year[i] <- ss$year; h$start_year_source[i] <- ss$src
  } else {
    h$start_year[i] <- ext
  }
}
h$project_status <- vapply(seq_len(nrow(h)), function(i)
  map_status(g("status_stated")[i], h$document_type[i], g("closure_year")[i]), character(1))
# A closing date later than the document's own date has not happened yet: the
# project is ongoing whatever the wording ("Effective completion 14 December
# 2023" in a final evaluation dated 10 January 2023, Morocco PACCZO).
for (i in seq_len(nrow(h))) {
  pd <- parse_doc_date(g("publication_date_stated")[i])
  cd <- parse_doc_date(paste(g("closure_year_quote")[i], g("status_stated")[i]))
  if (!is.na(pd) && !is.na(cd) && cd > pd && h$project_status[i] != "ongoing") {
    note(i, paste0("status: the closing date stated (", format(cd), ") is later than the document (", format(pd), "), so the project was still ongoing"))
    h$project_status[i] <- "ongoing"
  }
}
# readme: closure_year is "blank if ongoing" and holds actual years only. A
# closing year on an ongoing project is a plan (Morocco PACCZO: final
# evaluation of January 2023, completion extended to December 2023).
for (i in which(h$project_status == "ongoing" & nzchar(g("closure_year")))) {
  note(i, paste0("closure year left empty: the project was ongoing at the date of the document; planned or expected closing ",
                 g("closure_year")[i], " (", substr(g("closure_year_quote")[i], 1, 80), ")"))
  h$closure_year[i] <- ""
}

# geography
h$countries_ISO3 <- vapply(g("countries_stated"), function(cs) {
  iso <- iso3_list(cs); iso <- iso[iso %in% OPT$country_ISO3]; paste(iso, collapse = "; ")
}, character(1), USE.NAMES = FALSE)
# when the model listed no country, the African countries the document's own
# scope sentence and location notes name are taken, and the source says so
AFR_NAMES <- setNames(OPT$country_ISO3, OPT$country_name)
countries_in_text <- function(txt) {
  low <- tolower(txt)
  hit <- AFR_NAMES[vapply(names(AFR_NAMES), function(n) grepl(paste0("\\b", tolower(n), "\\b"), low), logical(1))]
  paste(unique(hit), collapse = "; ")
}
h$countries_from_text <- ""
for (i in which(!nzchar(h$countries_ISO3))) {
  v <- countries_in_text(paste(g("scope_stated")[i], g("location_notes")[i], g("location_count_basis")[i]))
  if (nzchar(v)) { h$countries_ISO3[i] <- v; h$countries_from_text[i] <- "yes" }
}
h$location_count <- vapply(g("location_count"), clean_count, character(1), USE.NAMES = FALSE)
h$location_count_estimated <- ifelse(!nzchar(h$location_count), "",
                                     ifelse(nzchar(g("location_count_qualifier")), "yes", "no"))
# s2-v1.5 (decision of Lolita, 19 Nov 2026): the scale is read from the text against the readme definitions for every
# project. The reading is given the countries where the project implemented interventions; a regional programme the
# project belongs to does not make a one-country project multinational.
scale_txt <- paste0("countries where this project implemented interventions: ", ifelse(nzchar(h$countries_ISO3), h$countries_ISO3, "not stated"),
                    " | scope: ", g("scope_stated"), " | locations: ", g("location_count"), " ", g("location_notes"))
h$project_scale <- ""
# s2-v1.8 (20 Nov 2026, after test run 17): the scale follows the places of the project's interventions (intervention
# pass, s1int_rows). Two countries or more: multinational. Every intervention with a place at a named place below the
# country: sub-national. Every intervention at country level (the country, nationwide, or national institutions with no
# place named): national. A mix goes to the reading below, which is now shown the interventions and their places.
.int_dir <- Sys.getenv("INT_OUT_DIR", file.path(OUT_DIR, "interventions"))
.ivf <- list.files(.int_dir, "^s1int_rows_.*\\.csv$", full.names = TRUE)
.IV <- if (length(.ivf)) tryCatch({ x <- read.csv(.ivf[order(file.mtime(.ivf), decreasing = TRUE)][1], stringsAsFactors = FALSE,
          colClasses = "character", encoding = "UTF-8"); x[is.na(x)] <- ""; x }, error = function(e) NULL) else NULL
.NATIONAL_WORDS <- "\\b(national|nationwide|country-wide|countrywide|ministr\\w*|government|polic(y|ies)|strateg(y|ies)|planning|institutions?)\\b"
.iv_lines <- character(nrow(h))
for (i in seq_len(nrow(h))) {
  iso <- trimws(strsplit(h$countries_ISO3[i], ";")[[1]]); iso <- iso[nzchar(iso)]
  if (length(iso) >= 2) { h$project_scale[i] <- "multinational"; note(i, paste0("project_scale: multinational, interventions in ", length(iso), " countries (", paste(iso, collapse = ", "), ")")); next }
  if (is.null(.IV)) next
  hint <- g("project_code_hint")[i]
  k <- if (nzchar(hint)) .IV$project_code_hint == hint else tolower(.IV$document) == tolower(g("document")[i])
  iv <- .IV[k, , drop = FALSE]; iv <- iv[!duplicated(paste(iv$document, iv$intervention_no)), , drop = FALSE]
  if (!nrow(iv)) next
  cn <- tolower(unique(trimws(c(unlist(strsplit(iv$countries, ";")), unlist(strsplit(g("countries_stated")[i], ";"))))))
  cn <- cn[nzchar(cn)]
  lev <- vapply(seq_len(nrow(iv)), function(r) {
    loc <- trimws(unlist(strsplit(iv$locations[r], ";"))); loc <- loc[nzchar(loc)]
    # s2-v1.11 (24 Nov 2026, study of places): the place rules of the intervention sheet (00_shared/place_rules.R). An
    # intervention that is only a plan or a proposal about places works at country level; a level word, a phrase or an
    # organisation is not a place; a list is its places; the country under another form or in words is the country.
    if (length(loc) && place_plan_only(iv$intervention_stated[r])) return("country")
    loc <- unlist(lapply(loc, place_split_list))
    loc <- loc[!nzchar(vapply(loc, place_name_problem, character(1)))]
    if (!length(loc)) return(if (grepl(.NATIONAL_WORDS, tolower(iv$intervention_stated[r]), perl = TRUE)) "country" else "unknown")
    c1 <- trimws(strsplit(iv$countries[r], ";")[[1]])[1] %||% ""; if (is.na(c1)) c1 <- ""
    isc <- vapply(loc, function(x) tolower(x) %in% cn || place_whole_country(x) || (nzchar(c1) && place_country_form(x, c1)) ||
                    grepl("^(national|nationwide|country-wide|whole country)$", tolower(x)), logical(1))
    if (all(isc)) "country" else "place"
  }, character(1))
  .iv_lines[i] <- paste0("interventions and their places: ", paste(sprintf("(%d) %s [%s]", seq_len(nrow(iv)), substr(squash(iv$intervention_stated), 1, 110),
                         ifelse(nzchar(iv$locations), iv$locations, "no place named")), collapse = "; "))
  known <- lev[lev != "unknown"]
  if (!length(known)) next
  if (all(known == "place")) { h$project_scale[i] <- "sub-national"; note(i, paste0("project_scale: sub-national, the ", length(known), " intervention(s) with a place are all at named places below the country")) }
  else if (all(known == "country")) { h$project_scale[i] <- "national"; note(i, paste0("project_scale: national, the ", length(known), " intervention(s) with a place are all at country level or with national institutions")) }
}
open_sc <- !nzchar(h$project_scale) & nzchar(trimws(paste(g("scope_stated"), g("location_notes"), h$countries_ISO3, .iv_lines)))
# the interventions first: the decision cache keys on the first 300 characters, and they are what the scale is judged on
scale_txt <- ifelse(nzchar(.iv_lines), paste0(.iv_lines, " | ", scale_txt), scale_txt)
# a project whose places include a district, region or province is not a community or household project (run 17,
# Zambia: 'community' for work across the Eastern Province); the levels come from the locations call
.lcf <- list.files(.int_dir, "^s1int_locations_.*\\.csv$", full.names = TRUE)
.LC <- if (length(.lcf)) tryCatch({ x <- read.csv(.lcf[order(file.mtime(.lcf), decreasing = TRUE)][1], stringsAsFactors = FALSE,
          colClasses = "character", encoding = "UTF-8"); x[is.na(x)] <- ""; x }, error = function(e) NULL) else NULL
.wide <- vapply(seq_len(nrow(h)), function(i) !is.null(.LC) && any(.LC$project_code_hint == g("project_code_hint")[i] &
  grepl("district|region|province|county|zoba|state|governorate|department|woreda|landscape|watershed|basin|national park|protected area", tolower(.LC$level_stated))), logical(1))
.lab_sc <- "project_scale (geographic level at which THIS project was carried out, judged from the countries where it implemented interventions and the places where it worked. Judge where MOST of the interventions take place: national when most of the work covers the whole country or is aimed at national institutions (policies, national planning, national systems, ministries), even if workshops are held in several regions; sub-national when most of the work is in selected regions, districts, islands, watersheds or sites of one country, even if it also supports national institutions; community or individual/household only when the whole project works in one village or a few communities or with individual households, not when it works at sites spread over districts or a province. A regional programme or a group of countries that the project belongs to does not make a project carried out in one country multinational)"
for (.wd in c(TRUE, FALSE)) {
  .w <- open_sc & (.wide == .wd)
  # with the interventions and their places in view the scale can be judged: 'unclear' is not offered then (run 18, Djibouti)
  .opts_sc <- if (.wd) setdiff(OPT$project_scale, c("community", "individual/household")) else OPT$project_scale
  for (.kn in c(TRUE, FALSE)) {
    .w2 <- .w & (nzchar(.iv_lines) == .kn)
    # a label of its own: the decision cache would otherwise return an earlier answer that is no longer an option
    if (any(.w2)) h$project_scale[.w2] <- llm_map(if (.kn) paste(.lab_sc, "The interventions and their places are given, so the scale can be judged: choose the option that fits where most of the work took place.") else .lab_sc, scale_txt[.w2], if (.kn) .opts_sc[!grepl("^unclear", .opts_sc)] else .opts_sc, DEFS$project_scale,
      na_rule = if (.kn) "The interventions and the places where they took place are given, with 'no place named' where the document names none: choose the option that fits where most of the work took place. Answer 'NOT STATED' only when no intervention is given." else "")
  }
}
if (nzchar(Sys.getenv("DEBUG_SCALE"))) { cat("DEBUG scale:", h$project_scale, "| open:", open_sc, "| wide:", .wide, "| iv:", nzchar(.iv_lines), "
") }
h$project_scale[startsWith(h$project_scale, "OTHER:")] <- "unclear/unspecified"

# rationale and framing
# s2-v1.8 (20 Nov 2026, test of the rationale prompt on 12 documents): a rationale passage gives a reason. Where the
# document states none, the model filled the fields with the objective, a component, an aim or what the project did
# (Comoros: "- The project restored 2,737 hectares"). Such a passage is not kept, with a note.
.rat_bad <- function(x, obj, problem_field) {
  t <- tolower(squash(x)); o <- tolower(squash(obj))
  if (!nzchar(t) || t == "not reported") return("")
  if (nzchar(o) && (t == o || (nchar(t) > 40 && nchar(o) > 40 && (grepl(substr(o, 1, 60), t, fixed = TRUE) || grepl(substr(t, 1, 60), o, fixed = TRUE)))))
    return("it is the objective statement")
  if (grepl("^\\W*the (overall |overarching |main |general |development )?(project('s)? )?(development )?objectives? (of the project )?(is|are|was|were)\\b", t, perl = TRUE))
    return("it is the objective statement")
  # s2-v1.9 (run 18, Eritrea and Gambia): "The overall goal of this Programme was ...", "The SPCR has the objectives of ..."
  if (grepl("^\\W*the (overall |overarching |main |general |ultimate )?(goal|aim|purpose)s? of (this|the) (project|programme|program)\\b|\\b(has|had) the (overall |main )?(objectives?|goals?|aims?) of\\b", t, perl = TRUE))
    return("it is the objective statement")
  if (grepl("^\\s*(-|•|\\(?[ivx]+\\)|component [0-9])", t, perl = TRUE)) return("it is a list item or a component, not a reason")
  if (grepl("\\b(the project|this project|it)\\s+(has\\s+|had\\s+)?(restored|established|built|constructed|trained|reached|supported|provided|implemented|achieved|installed|planted|developed|rehabilitated|distributed)\\b", t, perl = TRUE))
    return("it reports what the project did")
  # s2-v1.9 (run 18): an achievement with another subject ("The technical studies ... have improved the information base",
  # "Completed water harvesting infrastructure has proven effective", "rainwater harvesting systems are supporting irrigation")
  if ((grepl(paste0("\\b(has|have) (improved|proven|enabled|strengthened|contributed|benefit+ed|helped)\\b|\\b(is|are) (supporting|helping|enabling|improving|contributing)\\b|^\\W*completed\\b|",
                    "\\bnot only (assisted|helped|improved|enhanced|contributed)\\b|\\bwith farmers (establishing|planting|adopting)\\b"), t, perl = TRUE)) &&
      !grepl("\\b(has|have) not\\b", t, perl = TRUE))
    return("it reports what was achieved")
  # a lesson or a recommendation of the evaluation (Eritrea: "Hence, it is important to increase investments ...")
  if (grepl("\\b(hence|therefore|thus),? it is (important|necessary|recommended)\\b|\\blessons? learn|\\bit is recommended\\b", t, perl = TRUE))
    return("it is a lesson or a recommendation, not the situation before the project")
  # a finding of the evaluation on the project's own work (Ethiopia: "Private Sector Engagement: Engagement remained small-scale")
  if (grepl("^\\W*[a-z /&-]{3,40}: (engagement|implementation|uptake|coordination|participation|progress|delivery) (remained|was|has been|is)\\b", t, perl = TRUE))
    return("it is a finding of the evaluation on the project")
  if (problem_field && grepl("^\\W*the (overall |main )?(aim|goal|purpose)\\b|\\bobjectives? (is|are|was|were) to\\b|\\b(had|has) a (dual |twofold |double )?purpose\\b|\\bpurpose (was|is) to\\b", t, perl = TRUE))
    return("it states an aim, not the problem")
  # s2-v1.9 (run 18, Eritrea "It also focused on building capacity", Gambia "it targeted improving the information base")
  if (problem_field && grepl("\\b(it|the project|the programme|the program|the design( of the project)?)( also)? (targeted|focused on|aimed (at|to)|sought to)\\b", t, perl = TRUE))
    return("it states what the project aimed at, not the problem")
  ""
}
# s2-v1.9 (run 18): what the project does is not why it was needed (Morocco "To achieve these objectives, the project
# provides for ...", Kenya "The KCSAP brought together components to enable ...")
RAT_APPROACH_RX <- paste0("^\\W*to achieve (these|this|the) objectives?\\b|\\b(the project|this project|it) (provides for|will (provide|support|finance|establish))\\b|",
                          "\\bbrought together\\b[^.]{0,40}\\bcomponents?\\b|\\b(comprises?|consists? of)\\b[^.]{0,30}\\bcomponents?\\b|",
                          "\\b(it|the project|this project|the programme|the program)( also)? (focused on|targeted|aimed to|aims to|sought to|seeks to|carries out|carried out)\\b")
# Each passage of a field (passages are joined by "...") is judged on its own: a bad passage is removed and the
# others stay. For the project rationale, a passage already quoted as the climatic or non-climatic problem is removed.
.rat_clean <- function(x, obj, problem_field, other = character(0)) {
  if (!nzchar(squash(x)) || tolower(squash(x)) == "not reported") return(list(value = x, why = ""))
  seg <- trimws(strsplit(squash(x), "\\s*(\\.\\.\\.|…)\\s*")[[1]]); seg <- seg[nzchar(seg)]
  keep <- character(0); why <- character(0)
  for (s in seg) {
    w <- .rat_bad(s, obj, problem_field)
    ls <- tolower(s)
    if (!nzchar(w) && length(other) && any(vapply(other, function(o) nzchar(o) && grepl(substr(ls, 1, 80), tolower(squash(o)), fixed = TRUE), logical(1))))
      w <- "the passage is already quoted as the climatic or non-climatic problem"
    if (!nzchar(w) && !problem_field && grepl(RAT_APPROACH_RX, ls, perl = TRUE)) w <- "it describes what the project does, not why it was needed"
    if (nzchar(w)) why <- c(why, paste0(w, " (\"", substr(s, 1, 70), "\")")) else keep <- c(keep, s)
  }
  list(value = paste(keep, collapse = " ... "), why = paste(why, collapse = "; "))
}
# the passages as extracted, before the cleaning below: the framing reads them (run 18, Zambia: "This approach not only
# assisted in combating soil erosion and flooding" is not a problem statement, but it shows what the project addresses)
.rat_raw <- data.frame(clim = gc_chr(h, "rationale_climate"), proj = gc_chr(h, "rationale_project"), stringsAsFactors = FALSE)
for (.fld in c("rationale_climate", "rationale_nonclimate", "rationale_project")) {
  for (i in seq_len(nrow(h))) {
    .oth <- if (.fld == "rationale_project") c(h$rationale_climate[i], h$rationale_nonclimate[i]) else character(0)
    .r <- .rat_clean(h[[.fld]][i], h$objective_stated[i], .fld != "rationale_project", .oth)
    if (nzchar(.r$why)) {
      note(i, paste0(.fld, ": passage not kept, ", .r$why)); h[[.fld]][i] <- .r$value
      if (!nzchar(.r$value)) for (.c in paste0(.fld, c("_page", "_check"))) if (.c %in% names(h)) h[[.c]][i] <- ""
    }
  }
}
h$adaptation_framing <- ""
# s2-v1.8 (20 Nov 2026): 'explicit' is decided in code. Readme: adaptation or climate resilience is a stated objective.
# The objective names adaptation or resilience, or climate change without being only about mitigation (all ten gold
# projects coded explicit pass this; the two that are not, Malawi and Zambia, do not). The reading then chooses only
# between the other options, with the objective, the climatic rationale and the project rationale in view.
.obj <- tolower(g("objective_stated"))
.expl <- grepl("adapt|resilien|r\u00e9silien", .obj, perl = TRUE) |
  (grepl("climate change|climate variab|climate risk|climate shock|changement climatique", .obj) & !grepl("mitigation|emission|carbon", .obj))
h$adaptation_framing[.expl] <- "explicit adaptation objective"
for (i in which(.expl)) note(i, "adaptation_framing: explicit, the objective names adaptation, resilience or climate change")
fr_txt <- paste0("objective: ", g("objective_stated"), " | climatic rationale: ", .rat_raw$clim, " | why the project was needed: ", .rat_raw$proj)
open_fr <- !.expl & (nzchar(g("objective_stated")) | nzchar(.rat_raw$clim))
.fr_opts <- setdiff(OPT$adaptation_framing, "explicit adaptation objective")
# with a climatic rationale the framing can be determined, so 'unclear' is not offered (run 17, Zambia: 'unclear')
.has_clim <- nzchar(.rat_raw$clim) & tolower(.rat_raw$clim) != "not reported"
.lab_fr <- "adaptation_framing (how the project is framed as adaptation; the objective does not name adaptation or climate resilience, so it is not explicit)"
for (.ok in c(TRUE, FALSE)) {
  .w <- open_fr & (.has_clim == .ok)
  if (any(.w)) h$adaptation_framing[.w] <- llm_map(.lab_fr, fr_txt[.w], if (.ok) setdiff(.fr_opts, "unclear") else .fr_opts, DEFS$adaptation_framing)
}
h$adaptation_framing[startsWith(h$adaptation_framing, "OTHER:")] <- "unclear"
text_type <- function(...) {
  st <- c(...); st <- st[nzchar(st) & st != "skipped"]
  if (!length(st)) return("")
  ok <- grepl("^verified", st)
  if (all(ok)) "quoted" else if (!any(ok)) "paraphrased" else "quoted and paraphrased"
}
h$rationale_pages <- vapply(seq_len(nrow(h)), function(i) {
  p <- c(g("rationale_climate_page")[i], g("rationale_nonclimate_page")[i], g("rationale_project_page")[i])
  p <- unique(p[nzchar(p) & p != "0"]); if (length(p)) paste0("PDF p. ", paste(p, collapse = "; ")) else ""
}, character(1))
h$rationale_text_type <- vapply(seq_len(nrow(h)), function(i) text_type(
  if (nzchar(g("rationale_climate")[i])) g("rationale_climate_check")[i] else "",
  if (nzchar(g("rationale_nonclimate")[i])) g("rationale_nonclimate_check")[i] else "",
  if (nzchar(g("rationale_project")[i])) g("rationale_project_check")[i] else ""), character(1))
for (fld in c("rationale_climate", "rationale_nonclimate", "rationale_project")) h[[fld]] <- squash(g(fld))

# beneficiaries: every group the document names, each mapped on its own
ben_items <- lapply(seq_len(nrow(h)), function(i) {
  v <- split_items(g("target_groups_stated")[i])[[1]]
  if (!length(v) && nzchar(g("target_beneficiary_stated")[i])) v <- g("target_beneficiary_stated")[i]
  v
})
mb <- map_multi("target_beneficiary_project (who the project targets)", ben_items, OPT$target_beneficiary,
                DEFS$target_beneficiary, det = function(x) {
                  # "no group named": the document speaks of the population or of
                  # beneficiaries without naming a group. Coded 'other' until the
                  # proposed option 'individuals (no specified group)' is in the template.
                  if (grepl("no group named", tolower(x), fixed = TRUE)) return("other")
                  # s2-v1.4: plain farmers are producers; smallholder only when the document says so
                  if (grepl("farmers?", tolower(x)) && !grepl("small|subsistence|peasant|group|association|organi|union|cooperative", tolower(x))) return("producer")
                  d <- det_target(x); if (nzchar(d)) d else detect_beneficiary(x) })
# s2-v1.4: an item that names several groups gives each of them ('poor and vulnerable households'); 'other'
# stays only when no group at all is named
BEN_CUES <- c("vulnerable population" = "vulnerable", "low-income households" = "poor |poorest|low-income|ultra-poor",
              "household" = "households?", "community" = "communit", "women" = "wom[ae]n|female", "youth" = "youth|young",
              "cooperative" = "cooperatives?|saccos?", "pastoralist/herder" = "pastoral|herder|nomad",
              "female-headed households" = "female[- ]headed|women[- ](headed|led)")
mb$value <- vapply(seq_len(nrow(h)), function(i) {
  v <- trimws(strsplit(mb$value[i], ";", fixed = TRUE)[[1]]); v <- v[nzchar(v)]
  txt <- tolower(paste(ben_items[[i]], collapse = " | "))
  if (!grepl("no group named", txt, fixed = TRUE)) for (o in names(BEN_CUES)) if (grepl(BEN_CUES[o], txt, perl = TRUE)) v <- c(v, o)
  v <- unique(v); if (length(v) > 1) v <- setdiff(v, "other")
  paste(v, collapse = "; ")
}, character(1))
h$target_beneficiary_project <- mb$value
for (i in seq_len(nrow(h))) note(i, mb$other[i])

# GESI
gi <- map_multi("GESI_groups_targeted", split_items(g("GESI_groups_stated")), OPT$GESI_groups, DEFS$GESI_groups)
ga <- map_multi("GESI_approaches", split_items(g("GESI_approaches_stated")), OPT$GESI_approaches, DEFS$GESI_approaches)
gesi_absent <- grepl("does not address gender equality", g("GESI_project"))
h$GESI_mentioned <- ifelse(nzchar(gi$value) | nzchar(ga$value) | (nzchar(g("GESI_project")) & !gesi_absent), "yes",
                    ifelse(suppressWarnings(as.integer(g("kw_gender_pages"))) %in% 0L, "no", "unclear"))
# s2-v1.4: a GESI group is kept when its own wording or quote names it; smallholders and communities that are
# simply the beneficiaries are not GESI groups; 'other' only when it is alone
GROUP_CUES <- c("children/orphans" = "child|orphan|girls?|boys?|pupils?", "youth" = "youth|young", "elderly" = "elder|older (persons|people)|the aged",
                "women" = "wom[ae]n|female|gender", "female-headed households" = "female[- ]headed|women[- ](headed|led)", "widows" = "widow",
                "people with disabilities" = "disab", "people living with HIV or chronic illness" = "hiv|aids|chronic",
                "smallholder and subsistence farmers" = "vulnerable|marginal|disadvantag|poorest|exclu|subsistence",
                "other marginalized groups" = "marginal|disadvantag|vulnerable|minorit|exclu")
gi <- local({
  items <- split_items(g("GESI_groups_stated")); ev <- g("GESI_groups_evidence"); flat <- unlist(items)
  code1 <- if (length(flat)) map_multi("GESI_groups_targeted", as.list(flat), OPT$GESI_groups, DEFS$GESI_groups)$value else character(0)
  pos <- 0L; dropped <- 0L
  value <- vapply(seq_along(items), function(i) {
    out <- character(0)
    for (v in items[[i]]) {
      pos <<- pos + 1L
      k <- regexpr(substr(v, 1, 40), ev[i], fixed = TRUE)
      txt <- tolower(paste(v, if (k > 0) substr(ev[i], k, k + nchar(v) + 320) else ""))
      for (o in trimws(strsplit(code1[pos], ";", fixed = TRUE)[[1]])) {
        if (!nzchar(o)) next
        cue <- GROUP_CUES[o]
        if (is.na(cue) || grepl(cue, tolower(v), perl = TRUE) || (o %in% c("smallholder and subsistence farmers", "other marginalized groups") && grepl(cue, txt, perl = TRUE))) out <- c(out, o) else dropped <<- dropped + 1L
      }
    }
    out <- unique(out); if (length(out) > 1) out <- setdiff(out, "other")
    paste(out, collapse = "; ")
  }, character(1))
  cat("  GESI_groups_targeted       ", dropped, "group(s) set aside: not named in their own item", intToUtf8(10))
  list(value = value, other = gi$other)
})
h$GESI_groups_targeted <- ifelse(nzchar(gi$value), gi$value, ifelse(h$GESI_mentioned == "yes", "none stated", ""))
# s2-v1.3 (Lolita, 19 Nov 2026): an approach is coded only when it is explicit or very clear, never from general
# wording. Each item is coded on its own and kept when its wording or its quote carries a cue of the option.
GESI_CUES <- c(
  "gender/social analysis or GESI strategy/action plan" = "gender (and inclusion |and social inclusion )?(action )?plan|gender (analysis|assessment|diagnostic|strategy|audit)|social (analysis|assessment)|gesi (strategy|action|analysis|assessment)|needs assessment",
  "GESI objectives, targets or quotas" = "target|quota|goal of|at least [0-9]|objective of [0-9]",
  "sex/age-disaggregated indicators or data" = "disaggregat|by sex|by gender|by age|[0-9][0-9.,]* ?(%|percent)? ?(of them |of whom |were |are )?(women|female|males?|men|youth)|(women|females?|males?|youth)[^.;]{0,25}[0-9]",
  "dedicated GESI budget or staff" = "gender (specialist|expert|officer|focal|unit|budget|advisor)|gesi (specialist|officer|budget)|social inclusion (specialist|officer)|budget line",
  "targeted participation/outreach" = "women[- ]only|separate (women|consultation)|quota|specifically target|particularly,? women|especially (for )?(women|youth)|were targeted|targeted (at|mobili|outreach)|prioriti[sz]",
  "tailored services, training or technologies" = "local languages?|schedul|literacy|adapted to|tailored|flexible|within a one-hour|easier (to|for)|more accessible|suit(ed|able)? (to|for) women",
  "access to finance, inputs or assets" = "credit|loans?|grants?|inputs?|equipment|assets?|livestock|seeds?|vouchers?|cash|savings|materials|packages?|beehives|chicks",
  "land and natural resource rights/tenure" = "land (rights?|tenure|titl|allocat)|allocated land|tenure|access to (land|water|grazing)",
  "leadership and decision-making" = "decision|leader|committees?|boards?|chair|treasurer|secretar|governance",
  "household dialogue/social norms change" = "household (dialogue|methodolog)|social norms?|gender roles|norms",
  "income, jobs or livelihoods for target groups" = "incomes?|jobs?|employ|livelihoods?|enterprises?|business|workers|income[- ]generating",
  "labour- and time-saving measures (incl. childcare)" = "time|workloads?|labou?r[- ]saving|childcare|distance to water|drudgery",
  "local/indigenous knowledge" = "(indigenous|local|traditional) knowledge",
  "policy or institutional change for inclusion" = "polic(y|ies)|laws?|bills?|regulations?|by-?laws?|institutionali[sz]|curricul",
  "GESI-related results reported" = "[0-9]")
.gesi_group_cue <- "women|woman|female|girls?|youth|young|elder|disab|hiv|indigenous|marginal|vulnerable|widow|pastoral|minorit|poor|gender"
ga <- local({
  items <- split_items(g("GESI_approaches_stated")); ev <- g("GESI_approaches_evidence"); proj <- g("GESI_project")
  flat <- unlist(items)
  code1 <- if (length(flat)) map_multi("GESI_approaches", as.list(flat), OPT$GESI_approaches, DEFS$GESI_approaches)$value else character(0)
  pos <- 0L; kept <- 0L; dropped <- 0L
  value <- vapply(seq_along(items), function(i) {
    out <- character(0)
    for (v in items[[i]]) {
      pos <<- pos + 1L
      op <- trimws(strsplit(code1[pos], ";", fixed = TRUE)[[1]]); op <- op[nzchar(op)]
      # the quote that travels with this item
      k <- regexpr(paste0(substr(v, 1, 40), collapse = ""), ev[i], fixed = TRUE)
      q <- if (k > 0) substr(ev[i], k, k + nchar(v) + 420) else ""
      txt <- tolower(paste(v, q))
      for (o in op) {
        cue <- GESI_CUES[o]
        ok <- is.na(cue) || (grepl(cue, txt, perl = TRUE) && grepl(.gesi_group_cue, txt, perl = TRUE))
        if (ok) { out <- c(out, o); kept <<- kept + 1L } else dropped <<- dropped + 1L
      }
    }
    all_txt <- tolower(paste(ev[i], proj[i]))
    fig <- "[0-9][0-9.,]* ?(%|percent)? ?(of them |of whom |of the [a-z ]{0,20}|were |are )?(women|female|females|youth|girls)|(women|females?|youth|female[- ]headed households)[^.;]{0,30}[0-9]"
    if (grepl(fig, all_txt, perl = TRUE)) out <- c(out, "GESI-related results reported", "sex/age-disaggregated indicators or data")
    out <- unique(out); out <- c(setdiff(out, "other"), if (length(out) == 1 && identical(out, "other")) "other")
    paste(out, collapse = "; ")
  }, character(1))
  cat("  GESI_approaches            ", kept, "option(s) kept with an explicit cue,", dropped, "set aside as inferred from general wording", intToUtf8(10))
  list(value = value, other = ga$other)
})
h$GESI_approaches <- ifelse(nzchar(ga$value), ga$value, ifelse(h$GESI_mentioned == "yes", "none stated", ""))
for (i in seq_len(nrow(h))) { note(i, gi$other[i]); note(i, ga$other[i]) }
h$GESI_project <- vapply(g("GESI_project"), clean_gesi, character(1), USE.NAMES = FALSE)
h$GESI_pages <- vapply(seq_len(nrow(h)), function(i) {
  p <- unlist(strsplit(c(g("GESI_groups_pages")[i], g("GESI_approaches_pages")[i], g("GESI_project_page")[i]), "\\s*;\\s*"))
  p <- unique(p[nzchar(p) & p != "0"]); if (length(p)) paste0("PDF p. ", paste(p, collapse = "; ")) else ""
}, character(1))
h$GESI_text_type <- ifelse(nzchar(h$GESI_project) & !gesi_absent, "paraphrased", "")

# finance
for (m in c("budget_total", "budget_lead_share", "disbursed")) {
  v <- money_num(g(m)); h[[m]] <- ifelse(is.na(v), "", format_money(v))
}
# s2-v1.9 (run 18, Morocco PACCZO: budget "In US$ 9 970 000", disbursed "88 581 382 MAD"): the budget and the disbursed
# amount are entered in one currency. A disbursed figure printed in another currency is not entered; nothing is converted.
.cur_of <- function(s) {
  s <- tolower(s %||% "")
  if (grepl("n\\$|\\bnad\\b", s)) "NAD" else if (grepl("us\\$|\\busd\\b|\\$|dollars?", s)) "USD"
  else if (grepl("\\bmad\\b|\\bdhs?\\b|dirhams?", s)) "MAD" else if (grepl("\\buac?\\b|units? of account", s)) "UA"
  else if (grepl("\\beur\\b|euros?|€", s)) "EUR" else ""
}
for (i in seq_len(nrow(h))) {
  .cb <- .cur_of(g("budget_total_stated")[i]); .cd <- .cur_of(g("disbursed_stated")[i])
  if (nzchar(h$disbursed[i]) && nzchar(.cb) && nzchar(.cd) && .cb != .cd) {
    note(i, paste0("disbursed not entered: the document prints it in ", .cd, " (\"", substr(squash(g("disbursed_stated")[i]), 1, 40),
                   "\") and the budget in ", .cb, "; the amounts are not converted"))
    h$disbursed[i] <- ""
  }
}
h$finance_reporting_status <- ifelse(nzchar(h$budget_total) & nzchar(h$disbursed), "budget and disbursement reported",
                              ifelse(nzchar(h$budget_total), "budget only",
                              ifelse(nzchar(h$disbursed), "disbursement only", "not reported")))
h$budget_basis <- ifelse(nzchar(h$budget_total),
  vapply(g("budget_basis_stated"), map_budget_basis, character(1), USE.NAMES = FALSE), "")
h$budget_basis[nzchar(h$budget_total) & !nzchar(h$budget_basis)] <- "unclear"
h$currency <- vapply(seq_len(nrow(h)), function(i)
  if (nzchar(h$budget_total[i]) || nzchar(h$disbursed[i]))
    map_currency(g("currency")[i], strsplit(h$countries_ISO3[i], "; ")[[1]]) else "", character(1))
h$budget_year <- vapply(g("budget_year"), function(y) { m <- regmatches(y, regexpr("(19|20)[0-9]{2}", y)); if (length(m)) m else "" },
                        character(1), USE.NAMES = FALSE)
# s2-v1.7 (run 17, Lesotho): the approval year is kept only when its quote is an approval date; the year of
# "Project inception 08 October 2020" was entered for a document that prints no approval date
.appr_q <- g("budget_year_quote")
# s2-v1.9 (run 18, Eritrea: the quote is only "24.01.2017", printed under the column heading "Date approved"): a quote
# that is a date alone is an approval date when the text just before it on its page says so
.PGT_H <- list()
.before_on_page <- function(doc, pg, quote, n = 250) {
  pg <- suppressWarnings(as.integer(pg)); q <- squash(quote)
  if (!nzchar(doc %||% "") || is.na(pg) || nchar(q) < 6) return("")
  if (is.null(.PGT_H[[doc]])) {
    led <- tryCatch(read.csv(file.path(GL_ROOT, "04_Screening", "scope_screen.csv"), stringsAsFactors = FALSE, fileEncoding = "UTF-8-BOM"), error = function(e) NULL)
    path <- ""; if (!is.null(led)) { k <- which(tolower(led$filename) == tolower(basename(doc))); if (length(k)) path <- file.path(DOCS_ROOT, led$folder[k[1]], led$filename[k[1]]) }
    .PGT_H[[doc]] <<- if (nzchar(path) && file.exists(path)) tryCatch(suppressMessages(pdftools::pdf_text(path)), error = function(e) character(0)) else character(0)
  }
  x <- .PGT_H[[doc]]; if (pg < 1 || pg > length(x)) return("")
  t <- squash(x[pg]); k <- regexpr(q, t, fixed = TRUE)
  if (k < 0) return("")
  substr(t, max(1, k - n), k - 1)
}
.appr_cue <- "approv|endorse|board|approbation|date approved"
for (i in which(nzchar(h$budget_year) & !grepl(.appr_cue, tolower(.appr_q)))) {
  .ctx <- .before_on_page(gc_chr(h, "document")[i], g("budget_year_page")[i], .appr_q[i])
  if (grepl(.appr_cue, tolower(.ctx))) {
    note(i, paste0("budget_year: ", h$budget_year[i], " kept, the date is printed under an approval heading (\"...", substr(.ctx, max(1, nchar(.ctx) - 70), nchar(.ctx)), "\")"))
    next
  }
  note(i, paste0("budget_year: ", h$budget_year[i], " not kept, its quote is not an approval date (\"", substr(squash(.appr_q[i]), 1, 60), "\")"))
  h$budget_year[i] <- ""
}
h$exchange_rate_to_USD <- ifelse(h$currency == "USD", "1", "")
h$budget_total_USD <- ""; h$disbursed_USD <- ""; h$budget_share_africa_agri <- ""
fm <- mapply(map_funding_det, g("instrument_stated"), g("funder_names"), USE.NAMES = FALSE)
port <- tolower(g("funding_mechanism_portion"))
from_port <- vapply(port, function(p) paste(c(if (grepl("\\bloans?\\b|\\bcredits?\\b", p)) "loan",
  if (grepl("\\bgrants?\\b", p)) "grant", if (grepl("invest", p)) "investment", if (grepl("other", p)) "other"), collapse = "; "),
  character(1), USE.NAMES = FALSE)
fm[!nzchar(fm)] <- from_port[!nzchar(fm)]
fm <- unname(mapply(function(x, y) {            # s2-v1.3: loan or other named in the portion were missing from the cell in 5 of 12 projects
  v <- unique(trimws(c(strsplit(x, ";", fixed = TRUE)[[1]], strsplit(y, ";", fixed = TRUE)[[1]]))); v <- v[nzchar(v) & v != "unclear"]
  if (length(v)) paste(v[order(match(v, c("grant", "loan", "blended", "investment", "other")))], collapse = "; ") else x
}, fm, from_port))
# s2-v1.7 (run 16, Rwanda): "Investment Project Financing" is a category of World Bank operation, not an
# instrument; on its own it was mapped to 'investment' for a project financed by a small grant
.instr <- trimws(gsub("investment project financing", "", g("instrument_stated"), ignore.case = TRUE))
open_fm <- !nzchar(fm) & nzchar(.instr)
if (any(open_fm)) fm[open_fm] <- llm_map("funding_mechanism (financing instrument type)",
  paste0("instrument wording: ", .instr, " | portion: ", g("funding_mechanism_portion"))[open_fm],
  OPT$funding_mechanism, DEFS$funding_mechanism)
fm[startsWith(fm, "OTHER:")] <- "other"
h$funding_mechanism <- fm
h$funding_mechanism_portion <- vapply(g("funding_mechanism_portion"), function(x) clean_funding_portion(x)$value,
                                      character(1), USE.NAMES = FALSE)
# s2-v1.4: the shares of one mechanism are summed (two trust-fund grants are one 'grant'); 'other-other' is 'other'
h$funding_mechanism_portion <- vapply(h$funding_mechanism_portion, function(x) {
  if (!nzchar(x)) return(x)
  pt <- trimws(strsplit(x, " + ", fixed = TRUE)[[1]])
  lbl <- trimws(sub("[(][^()]*[)]$", "", pt)); lbl <- sub("^other ?- ?other$", "other", lbl)
  pct <- suppressWarnings(as.numeric(gsub("[^0-9.]", "", ifelse(grepl("[(][^()]*[)]$", pt), sub("^.*[(]([^()]*)[)]$", "[1]", pt), ""))))
  pct <- suppressWarnings(as.numeric(vapply(pt, function(z) { m <- regmatches(z, regexpr("[0-9][0-9.]*(?= ?%[)]$)", z, perl = TRUE)); if (length(m)) m else NA_character_ }, character(1))))
  if (any(is.na(pct)) || !any(duplicated(lbl))) return(paste(ifelse(is.na(pct), lbl, paste0(lbl, " (", pct, "%)")), collapse = " + "))
  u <- unique(lbl)
  paste(vapply(u, function(l) paste0(l, " (", round(sum(pct[lbl == l]), 1), "%)"), character(1)), collapse = " + ")
}, character(1), USE.NAMES = FALSE)
h$finance_notes <- vapply(seq_len(nrow(h)), function(i) {
  parts <- c(squash(g("finance_notes")[i]),
             budget_notes_for(h$budget_total[i], h$budget_lead_share[i]),
             if (nzchar(g("budget_basis_stated")[i])) paste0("budget figure labelled '", squash(g("budget_basis_stated")[i]), "'") else "",
             if (h$currency[i] == "unclear") paste0("currency as printed: ", g("currency")[i]) else "")
  paste(parts[nzchar(parts)], collapse = "; ")
}, character(1))

# source and traceability
h$evidence_depth <- g("evidence_depth")
h$zotero_key <- gc_chr(h, "zotero_key")
h$location_notes <- squash(g("location_notes"))

# year fields outside the template's range are kept and flagged
for (i in seq_len(nrow(h))) for (yf in c("publication_year", "start_year", "closure_year", "budget_year")) {
  y <- suppressWarnings(as.integer(h[[yf]][i]))
  if (!is.na(y) && (y < 2015 || y > 2025)) note(i, paste0(yf, " ", y, " is outside the template's 2015-2025 range"))
}
for (fl in grep("_flag$", names(h), value = TRUE)) for (i in which(nzchar(h[[fl]]))) note(i, paste0(sub("_flag$", "", fl), ": ", h[[fl]][i]))

# ------------------------------------------------- evidence beside values ---
# <field>_source: the words on the page and the page, plus the fact-check
# verdict, or the provenance when the value did not come off a page
src_cell <- function(quote, page, check = "", prov = "") {
  quote <- squash(quote); page <- as.character(page)
  s <- if (nzchar(quote)) paste0("\"", substr(quote, 1, 400), "\"", if (nzchar(page) && page != "0") paste0(" (PDF p. ", page, ")") else "") else ""
  if (nzchar(check) && nzchar(s)) s <- paste0(s, " [", check, "]")
  if (nzchar(prov)) s <- paste(c(s[nzchar(s)], prov), collapse = " | ")
  s
}
SRC <- list(
  project_title    = c("project_title_raw", "project_title_page", "project_title_check", "project_title_provenance"),
  project_id       = c("project_id", "project_id_page", "project_id_check", "project_id_provenance"),
  project_lead     = c("project_lead_name", "project_lead_page", "project_lead_name_check", ""),
  publication_year = c("publication_year", "publication_year_page", "", "publication_year_provenance"),
  closure_year     = c("closure_year_quote", "closure_year_page", "closure_year_check", ""),
  project_status   = c("status_stated", "status_page", "status_stated_check", ""),
  countries_ISO3   = c("countries_stated", "scope_page", "", ""),
  project_scale    = c("scope_stated", "scope_page", "scope_stated_check", ""),
  location_count   = c("location_count_basis", "location_notes_page", "", ""),
  location_notes   = c("location_notes", "location_notes_page", "", ""),
  adaptation_framing = c("objective_stated", "objective_page", "objective_stated_check", ""),
  rationale_climate = c("rationale_climate", "rationale_climate_page", "rationale_climate_check", ""),
  rationale_nonclimate = c("rationale_nonclimate", "rationale_nonclimate_page", "rationale_nonclimate_check", ""),
  rationale_project = c("rationale_project", "rationale_project_page", "rationale_project_check", ""),
  target_beneficiary_project = c("target_beneficiary_stated", "target_beneficiary_page", "target_beneficiary_stated_check", ""),
  GESI_groups_targeted = c("GESI_groups_evidence", "", "GESI_groups_stated_check", ""),
  GESI_approaches  = c("GESI_approaches_evidence", "", "GESI_approaches_stated_check", ""),
  GESI_project     = c("GESI_project_quote", "GESI_project_page", "GESI_project_check", ""),
  budget_total     = c("budget_total_stated", "budget_total_page", "budget_total_check", ""),
  budget_basis     = c("budget_basis_stated", "budget_total_page", "", ""),
  disbursed        = c("disbursed_stated", "disbursed_page", "disbursed_check", ""),
  currency         = c("currency", "currency_page", "currency_check", ""),
  budget_year      = c("budget_year_quote", "budget_year_page", "budget_year_check", ""),
  funding_mechanism = c("instrument_stated", "instrument_page", "instrument_stated_check", ""),
  funding_mechanism_portion = c("funding_mechanism_portion", "", "", ""),
  funder           = c("funder_names", "", "funder_names_check", ""),
  implementor      = c("implementor_names", "", "implementor_names_check", ""),
  document_type    = c("document_type_stated", "document_type_page", "document_type_stated_check", ""),
  resource_id      = c("resource_id", "resource_id_page", "resource_id_check", "resource_id_provenance"),
  evidence_depth   = c("", "", "", "evidence_depth_provenance"),
  reference_link_1 = c("", "", "", "reference_link_1_provenance"))
for (fld in names(SRC)) {
  s <- SRC[[fld]]
  if (fld == "countries_ISO3") s[1] <- "countries_stated"
  h[[paste0(fld, "_source")]] <- vapply(seq_len(nrow(h)), function(i)
    src_cell(if (nzchar(s[1])) g(s[1])[i] else "", if (nzchar(s[2])) g(s[2])[i] else "",
             if (nzchar(s[3])) g(s[3])[i] else "", if (nzchar(s[4])) g(s[4])[i] else ""), character(1))
}
# one quote per beneficiary group (Session 1 v3.1) replaces the single passage
tge <- g("target_groups_evidence")
h$target_beneficiary_project_source <- ifelse(nzchar(tge),
  paste0(tge, ifelse(nzchar(g("target_groups_stated_check")), paste0(" [", g("target_groups_stated_check"), "]"), "")),
  h$target_beneficiary_project_source)
h$countries_ISO3_source <- ifelse(h$countries_from_text == "yes",
  paste0("countries named in the document's scope and location passages: \"", substr(squash(paste(g("scope_stated"), g("location_notes"))), 1, 300), "\""),
  h$countries_ISO3_source)
h$start_year_source <- ifelse(nzchar(h$start_year_source), h$start_year_source,
  vapply(seq_len(nrow(h)), function(i) src_cell(g("start_year_quote")[i], g("start_year_page")[i], g("start_year_check")[i]), character(1)))
h$extraction_notes <- vapply(notes, function(n) paste(unique(n), collapse = " | "), character(1))

# ------------------------------------------------- one row per project -----
# The template's unit is the project: documents with the same project key make
# one row. Main document: completion report or final evaluation first, then
# impact, mid-term, progress; the latest publication year breaks a tie.
TEMPLATE_COLS <- c("project_code", "project_title", "project_id", "project_lead",
  "publication_year", "start_year", "closure_year", "project_status", "countries_ISO3",
  "project_scale", "location_count", "location_count_estimated", "location_notes",
  "adaptation_framing", "rationale_climate", "rationale_nonclimate", "rationale_project",
  "rationale_pages", "rationale_text_type", "target_beneficiary_project", "GESI_mentioned",
  "GESI_groups_targeted", "GESI_approaches", "GESI_project", "GESI_pages", "GESI_text_type",
  "finance_reporting_status", "budget_total", "budget_basis", "disbursed", "currency",
  "budget_year", "exchange_rate_to_USD", "budget_total_USD", "disbursed_USD",
  "budget_share_africa_agri", "funding_mechanism", "funding_mechanism_portion", "funder",
  "implementor", "finance_notes", "document_type", "resource_id", "evidence_depth",
  "zotero_key", "reference_link_1", "reference_link_2", "reference_link_3",
  "reference_link_4", "extractor", "extraction_date", "qa_status", "qa_reviewer",
  "extraction_notes")
stopifnot(length(TEMPLATE_COLS) == 54)
for (cc in TEMPLATE_COLS) if (!cc %in% names(h)) h[[cc]] <- ""
# documents with the same project identifier are one project, whatever code
# the run gave them (a pilot manifest numbers documents, not projects)
h$project_key <- ifelse(nzchar(g("project_id")), paste0("id:", toupper(gsub("[[:space:]]+", "", g("project_id")))),
                 ifelse(nzchar(g("project_code_hint")), g("project_code_hint"), g("document")))
DOC_RANK <- c("completion report" = 1, "final/terminal evaluation" = 1, "impact evaluation" = 2,
              "mid-term evaluation" = 3, "progress/monitoring report" = 4)
h$doc_rank <- ifelse(h$document_type %in% names(DOC_RANK), DOC_RANK[h$document_type], 5)
FILLABLE <- setdiff(TEMPLATE_COLS, c("project_code", "document_type", "resource_id", "reference_link_1",
  "reference_link_2", "reference_link_3", "reference_link_4", "extractor", "extraction_date", "qa_status",
  "qa_reviewer", "extraction_notes", "publication_year", "evidence_depth"))
keys <- unique(h$project_key)
# Project codes continue the template's own numbering: the location register
# already holds codes of earlier projects (P0001.1, P0041.3 ...), so a run
# starts after the highest P number found there, never on top of it.
# FIRST_PROJECT_NO overrides. The codes stay provisional until the team enters
# the rows in the master database.
first_no <- suppressWarnings(as.integer(Sys.getenv("FIRST_PROJECT_NO", "")))
if (is.na(first_no)) first_no <- local({
  ids <- openxlsx::read.xlsx(TEMPLATE_XLSX, sheet = SHEET_LOCATIONS)$location_id
  n <- suppressWarnings(as.integer(sub("^P([0-9]+)\\..*$", "\\1", ids[grepl("^P[0-9]+\\.", ids)])))
  if (length(n) && any(!is.na(n))) max(n, na.rm = TRUE) + 1L else 1L
})
cat("  project codes start at", sprintf("P%04d", first_no), "\n")
out <- lapply(seq_along(keys), function(n) {
  d <- h[h$project_key == keys[n], , drop = FALSE]
  d <- d[order(d$doc_rank, -suppressWarnings(as.integer(d$publication_year)), na.last = TRUE), , drop = FALSE]
  r <- d[1, , drop = FALSE]
  extra <- character(0)
  if (nrow(d) > 1) {
    for (fld in FILLABLE) {
      if (nzchar(r[[fld]][1])) next
      k <- which(nzchar(d[[fld]]))[1]
      if (is.na(k)) next
      r[[fld]] <- d[[fld]][k]
      sf <- paste0(fld, "_source"); if (sf %in% names(d)) r[[sf]] <- d[[sf]][k]
      extra <- c(extra, paste0(fld, " from ", d$document[k]))
    }
    links <- d$reference_link_1[-1]; links[!nzchar(links)] <- d$document[-1][!nzchar(links)]
    for (k in seq_len(min(3, length(links)))) r[[paste0("reference_link_", k + 1)]] <- links[k]
    if (length(links) > 3) extra <- c(extra, paste0("further documents: ", paste(links[-(1:3)], collapse = "; ")))
    r$evidence_depth <- as.character(max(suppressWarnings(as.integer(d$evidence_depth)), na.rm = TRUE))
  }
  r$documents <- paste(d$document, collapse = "; ")
  r$main_document <- d$document[1]
  if (length(extra)) r$extraction_notes <- paste(c(r$extraction_notes[nzchar(r$extraction_notes)],
    paste0("filled from other documents of the project: ", paste(extra, collapse = "; "))), collapse = " | ")
  r$project_code <- sprintf("P%04d", first_no + n - 1)
  r
})
p <- dplyr::bind_rows(out)
# s2-v1.9 (run 18, Morocco PACCZO): the merge above fills an empty field of the main document from another document
# of the project. The closing year the rules had emptied (the project was ongoing at the date of the final evaluation)
# came back from the mid-term report's implementation period. An ongoing project has no closing year.
for (i in which(p$project_status == "ongoing" & nzchar(p$closure_year))) {
  p$extraction_notes[i] <- paste(c(p$extraction_notes[i][nzchar(p$extraction_notes[i])], paste0("closure year ", p$closure_year[i],
    " from another document of the project left empty: the project was ongoing at the date of the main document")), collapse = " | ")
  p$closure_year[i] <- ""
  if ("closure_year_source" %in% names(p)) p$closure_year_source[i] <- ""
}

# ---------------------------------------------- missing-value conventions ---
# template: text and coded fields 'not reported' when the document is silent,
# numeric fields blank; page and text-type columns follow their text
NR_FIELDS <- c("project_title", "project_id", "project_lead", "project_status", "countries_ISO3",
  "project_scale", "location_notes", "adaptation_framing", "rationale_climate", "rationale_nonclimate",
  "rationale_project", "target_beneficiary_project", "GESI_mentioned", "GESI_project",
  "funding_mechanism", "funding_mechanism_portion", "funder", "implementor", "finance_notes",
  "document_type", "resource_id")
for (fld in NR_FIELDS) p[[fld]][!nzchar(p[[fld]])] <- NR
p$GESI_project[p$GESI_project == NR & p$GESI_mentioned == "no"] <- "The document does not address gender equality or social inclusion."
p$extractor <- paste0("AI (", MODEL, ")")
p$extraction_date <- format(Sys.Date())
p$qa_status <- "not reviewed"
p$qa_reviewer <- ""
p$harmonize_version <- PROMPT_VERSION
p$session1_file <- basename(s1_csv)

SOURCE_COLS <- paste0(c(names(SRC), "start_year"), "_source")
# s2-v1.11 (24 Nov 2026, "all pages in sources are wrong"): every quote is cited at the page that prints it, with the
# printed page number when the page has one (00_shared/page_locator.R); rationale_pages and GESI_pages follow
source(file.path(REPO, "R", "00_shared", "page_locator.R"))
p <- pl_fix_frame(p, intersect(SOURCE_COLS, names(p)),
                  list(rationale_pages = c("rationale_climate_source", "rationale_nonclimate_source", "rationale_project_source"),
                       GESI_pages = c("GESI_groups_targeted_source", "GESI_approaches_source", "GESI_project_source")),
                  function(i) { ds <- trimws(strsplit(paste(p$documents[i] %||% "", p$main_document[i] %||% "", sep = ";"), ";")[[1]]); unique(ds[nzchar(ds)]) })
# s2-v1.12 (25 Nov 2026, Lolita: "I want quote only"): the rationale fields keep only the passages printed in the
# document; GESI_project is the document's passage (GESI_project_quote) when the text given is not printed; a quote of a
# source cell that is not printed is replaced by a marker (00_shared/quote_gate.R)
source(file.path(REPO, "R", "00_shared", "quote_gate.R"))
.qn <- c(passages = 0L, emptied = 0L, gesi = 0L, sources = 0L)
for (i in seq_len(nrow(p))) {
  dd <- trimws(strsplit(paste(p$documents[i] %||% "", p$main_document[i] %||% "", sep = ";"), ";")[[1]]); dd <- unique(dd[nzchar(dd)])
  note <- character(0)
  for (f in c("rationale_climate", "rationale_nonclimate", "rationale_project")) {
    k <- qg_keep(dd, p[[f]][i])
    if (!k$all_ok) {
      p[[f]][i] <- k$text; .qn["passages"] <- .qn["passages"] + k$dropped
      if (!length(k$kept)) .qn["emptied"] <- .qn["emptied"] + 1L
      if (k$dropped) note <- c(note, sprintf("%s: %d passage(s) not printed in the document removed%s", f, k$dropped, if (!length(k$kept)) ", none left" else ""))
    }
  }
  g <- p$GESI_project[i]
  if (!grepl("^The document does not address", g)) {
    k <- qg_keep(dd, g)
    if (!k$all_ok) {
      q <- qg_keep(dd, p$GESI_project_quote[i] %||% "")
      p$GESI_project[i] <- if (length(q$kept)) paste(q$kept, collapse = " ... ") else k$text
      .qn["gesi"] <- .qn["gesi"] + 1L
      note <- c(note, if (length(q$kept)) "GESI_project: the summary given is replaced by the document's passage" else "GESI_project: text not printed in the document removed")
    }
  }
  for (cc in intersect(SOURCE_COLS, names(p))) {
    r <- qg_source(p[[cc]][i], dd)
    if (r$removed) { p[[cc]][i] <- r$text; .qn["sources"] <- .qn["sources"] + r$removed }
  }
  if (length(note)) p$extraction_notes[i] <- squash(paste(p$extraction_notes[i], paste0("Quotes only: ", paste(note, collapse = "; "), ".")))
}
.has_txt <- function(x) nzchar(x) & !tolower(trimws(x)) %in% QG_EMPTY
p$rationale_text_type <- ifelse(.has_txt(p$rationale_climate) | .has_txt(p$rationale_nonclimate) | .has_txt(p$rationale_project), "quoted", "")
p$GESI_text_type <- ifelse(.has_txt(p$GESI_project) & !grepl("^The document does not address", p$GESI_project), "quoted", "")
cat("  quotes only: ", .qn["passages"], " rationale passage(s) not printed removed (", .qn["emptied"], " field(s) left empty); GESI_project replaced or cut in ",
    .qn["gesi"], " project(s); ", .qn["sources"], " source quote(s) not printed replaced by a marker
", sep = "")
diag <- setdiff(names(p), c(TEMPLATE_COLS, SOURCE_COLS))
p <- p[, c(TEMPLATE_COLS, SOURCE_COLS, c("project_key", "documents", "main_document", setdiff(diag, c("project_key", "documents", "main_document"))))]

s1_model <- if ("model" %in% names(s1) && nzchar(s1$model[1])) gsub("[^a-z0-9]+", "-", tolower(s1$model[1])) else "unknown"
stamp <- paste0(s1_model, "_", format(Sys.time(), "%Y%m%d_%H%M"))
out1 <- file.path(OUT_DIR, paste0("harmonized_", stamp, ".csv"))
write_csv(p, out1, na = "")
cat("harmonised:", out1, "\n  ", nrow(p), "project(s) from", nrow(h), "document(s);",
    length(TEMPLATE_COLS), "template columns +", length(SOURCE_COLS), "source columns +",
    ncol(p) - length(TEMPLATE_COLS) - length(SOURCE_COLS), "diagnostic columns\n")
cat("actors:", sum(!startsWith(unname(amap), "NEW:")), "matched,", sum(startsWith(unname(amap), "NEW:")), "proposed new\n")

# The API's own token counts for this session, so the cost of a run is measured
# and not estimated (17 Nov 2026). catalogues/run_costs.csv is filled from these.
local({
  tu <- tryCatch(ellmer::token_usage(), error = function(e) NULL)
  if (is.data.frame(tu) && nrow(tu)) {
    uf <- file.path(OUT_DIR, paste0("token_usage_harmonize_", format(Sys.time(), "%Y%m%d_%H%M"), ".csv"))
    utils::write.csv(tu, uf, row.names = FALSE)
    cat("token usage:", uf, "\n")
  }
})
