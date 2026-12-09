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

MODEL <- Sys.getenv("HARMONIZE_MODEL", "gpt-5-mini")
PROMPT_VERSION <- "s2-v1.1"   # v1.1 (17 Nov 2026, after the pilot v2 test run): budget basis read from financing-plan labels; the lead of a World Bank or AfDB form set by the document family; proposed actor codes written into the cells; a closing date later than the document makes the project ongoing. v1.0 (16 Nov 2026): the 11 November template (54 columns, one row per project, paired source columns, 'not reported' / 'unclear', multi-value coded fields, ISO3 actor-code proposals, start year from the screening)
DRY <- nzchar(Sys.getenv("HARMONIZE_DRY"))
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (.p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"),
               file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(.p)) { readRenviron(.p); break }

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
OUT_DIR <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction"))
source(file.path(REPO, "R", "00_shared", "paths.R"))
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
  chat <- chat_openai(model = MODEL, system_prompt = paste(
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
  res <- tryCatch(chat$chat_structured(prompt, type = spec),
                  error = function(e) { warning(field, ": ", conditionMessage(e)); NULL })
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
    chat <- chat_openai(model = MODEL, system_prompt = paste(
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
    res <- tryCatch(chat$chat_structured(paste0("ORGANISATIONS AND CANDIDATES:\n", paste(lines, collapse = "\n")),
                                         type = spec), error = function(e) NULL)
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
n_ctry <- lengths(strsplit(h$countries_ISO3, ";"))
scale_det <- ifelse(n_ctry > 1, "multinational", "")
scale_txt <- paste0("scope: ", g("scope_stated"), " | locations: ", g("location_count"), " ", g("location_notes"))
h$project_scale <- scale_det
open_sc <- !nzchar(scale_det) & nzchar(trimws(paste(g("scope_stated"), g("location_notes"))))
if (any(open_sc)) h$project_scale[open_sc] <- llm_map("project_scale (geographic level of the project)",
  scale_txt[open_sc], OPT$project_scale, DEFS$project_scale)
h$project_scale[startsWith(h$project_scale, "OTHER:")] <- "unclear/unspecified"

# rationale and framing
h$adaptation_framing <- ""
fr_txt <- paste0("objective: ", g("objective_stated"), " | climatic rationale: ", g("rationale_climate"))
open_fr <- nzchar(g("objective_stated")) | nzchar(g("rationale_climate"))
if (any(open_fr)) h$adaptation_framing[open_fr] <- llm_map("adaptation_framing (how explicitly the project is framed as adaptation)",
  fr_txt[open_fr], OPT$adaptation_framing, DEFS$adaptation_framing)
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
                  d <- det_target(x); if (nzchar(d)) d else detect_beneficiary(x) })
h$target_beneficiary_project <- mb$value
for (i in seq_len(nrow(h))) note(i, mb$other[i])

# GESI
gi <- map_multi("GESI_groups_targeted", split_items(g("GESI_groups_stated")), OPT$GESI_groups, DEFS$GESI_groups)
ga <- map_multi("GESI_approaches", split_items(g("GESI_approaches_stated")), OPT$GESI_approaches, DEFS$GESI_approaches)
gesi_absent <- grepl("does not address gender equality", g("GESI_project"))
h$GESI_mentioned <- ifelse(nzchar(gi$value) | nzchar(ga$value) | (nzchar(g("GESI_project")) & !gesi_absent), "yes",
                    ifelse(suppressWarnings(as.integer(g("kw_gender_pages"))) %in% 0L, "no", "unclear"))
h$GESI_groups_targeted <- ifelse(nzchar(gi$value), gi$value, ifelse(h$GESI_mentioned == "yes", "none stated", ""))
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
h$exchange_rate_to_USD <- ifelse(h$currency == "USD", "1", "")
h$budget_total_USD <- ""; h$disbursed_USD <- ""; h$budget_share_africa_agri <- ""
fm <- mapply(map_funding_det, g("instrument_stated"), g("funder_names"), USE.NAMES = FALSE)
port <- tolower(g("funding_mechanism_portion"))
from_port <- vapply(port, function(p) paste(c(if (grepl("\\bloans?\\b|\\bcredits?\\b", p)) "loan",
  if (grepl("\\bgrants?\\b", p)) "grant", if (grepl("invest", p)) "investment", if (grepl("other", p)) "other"), collapse = "; "),
  character(1), USE.NAMES = FALSE)
fm[!nzchar(fm)] <- from_port[!nzchar(fm)]
open_fm <- !nzchar(fm) & nzchar(g("instrument_stated"))
if (any(open_fm)) fm[open_fm] <- llm_map("funding_mechanism (financing instrument type)",
  paste0("instrument wording: ", g("instrument_stated"), " | portion: ", g("funding_mechanism_portion"))[open_fm],
  OPT$funding_mechanism, DEFS$funding_mechanism)
fm[startsWith(fm, "OTHER:")] <- "other"
h$funding_mechanism <- fm
h$funding_mechanism_portion <- vapply(g("funding_mechanism_portion"), function(x) clean_funding_portion(x)$value,
                                      character(1), USE.NAMES = FALSE)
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
