##############################################################################
# extract_interventions.R - SESSION 1 for the project_intervention-specific
# sheet of the 11 November 2026 template (one row per RESULT; an intervention
# with several results repeats on each of its rows).
#
# Renamed from extract_locations.R on 16 Nov 2026: the sheet used to be
# location-specific and is now intervention-specific. Two passes per document:
#   locations      every named place in Africa where the project worked (for
#                  the location_codes register)
#   interventions  every intervention, with its place, subsector, rationale
#                  (climatic and non-climatic), beneficiary and GESI, and the
#                  results the document ties to it (value, baseline, target,
#                  year, qualifier, sub-group values, method, source, page)
# Results reported only for the whole project come from extract_verbatim.R
# (session1_results_*.csv); harmonize_interventions.R joins the two.
# NO controlled-vocabulary choices here: subsector type, result level and
# metric, beneficiary category and location codes are assigned in Session 2.
#
# Usage:
#   Rscript R/05_extract/extract_interventions.R manifest.csv   # project_code,pdf,focus
#   Rscript R/05_extract/extract_interventions.R doc.pdf
#   EXTRACT_MODE=probe    -> locations group only (plumbing test)
#   EXTRACT_MODEL=...     -> model override (default gpt-6.1-terra; REASONING_EFFORT, default medium)
#   EXTRACT_OUT_DIR=...   -> output folder (default outputs/extraction/interventions)
#   EXTRACT_REPLAY=dir    -> no model call: read the saved s1int_*.json answers
# Requires OPENAI_API_KEY (~/.Renviron).
##############################################################################

suppressPackageStartupMessages({
  library(ellmer); library(pdftools); library(jsonlite); library(readr)
})

MODE  <- Sys.getenv("EXTRACT_MODE", "pilot")
MODEL <- Sys.getenv("EXTRACT_MODEL", "gpt-6.1-terra")
REASONING_EFFORT <- Sys.getenv("REASONING_EFFORT", "medium")   # set in every call (9 Dec 2026): gpt-5-mini and gpt-5 were retired on 11 Dec 2026, and newer models do not all default to medium
PROMPT_VERSION <- "int-v2.6"   # v2.6 (25 Nov 2026, Lolita: "I want quote only"): every "_stated" field is copied word for word, omissions shown with ' ... ' (rule 5; intervention, subsector, beneficiaries, GESI, method). v2.5 (24 Nov 2026, study of places; built on v2.3, the version of run 18; v2.4 was the version of run 19, not adopted): places only where the project implemented something, not the subjects of its studies, plans or proposals; evaluators' visited sites are places when the project worked there; level words, phrases and organisations are not place names; one spelling per place; the whole country in words gives the country; where complete lists sit (footnotes, tables with places as column headings, works by commune, committees by site, field-visit schedules). v2.3 (20 Nov 2026): a component is split only when the document reports results for its lines of work separately, and a result goes to the most specific intervention its quote names. v2.2 (20 Nov 2026): a place named with a figure of the project is a place of the project; units say what is counted and what happened to it; management figures are not results. v2.1 (20 Nov 2026, after test run 16): applications to a call are not results. v2.0 (20 Nov 2026): the prompts are rewritten and moved to 00_shared/prompts_extraction.R, following the OpenAI GPT-5 and Anthropic prompting guidance: one system prompt with the rules of evidence, the document first and the task last, XML tags around the document and around what the code hands over, plain sentences without capitals, every rule stated once, an empty field always allowed. Contradictions removed (results without a number are no longer asked for; two values for one result are two entries, not a note; value_type marks a figure that turns out not to be an achieved value, and the code removes it).Same fields as before. v1.7 (20 Nov 2026): an intervention's places are those of that line of work; figures of another funder's operation are not results. v1.6 (19 Nov 2026): result_stated is a one-sentence statement a reader understands without the document. v1.5 (18 Nov 2026, after test run 8): people first; the lines of an annex list under a total are not results. v1.4 (17 Nov 2026, before test run 4): the quote of a result must contain its value. v1.3 (17 Nov 2026, after test run 3): the project's own reports, posters, press coverage, study tours and office equipment are not results. v1.2 (17 Nov 2026, after test run 2): the list handed over is NOT complete (it comes mainly from tables), so this pass reads each intervention's narrative and ADDS the achieved results missing from the list, with or without a number. In test run 2 it trusted the list, added about 20 results where run 1 had contributed over a hundred, and 30 gold results stated in running text were lost. v1.1 (17 Nov 2026, after the pilot v2 test run): results are extracted ONCE, by extract_verbatim.R; this pass receives that numbered list and says which intervention each result belongs to (result_refs), so the same result no longer comes out of both passes (147 repeated rows in the test run). An intervention is a component or a distinct line of work, not each activity (133 interventions where the gold standard has 49). v1.0 (16 Nov 2026): interventions with nested results for the intervention-specific sheet; climatic and non-climatic rationale, GESI per intervention, baseline/target/year/qualifier/sub-group values per result. Previous history (loc-v1.x) under extract_locations.R:   # v1.5 (29 Sep 2026): decimals kept, value_type and category per row, every result listed (main ones chosen in code), AfDB three-decimal numbers, where sites are listed; v1.4: ultimate + evidenced beneficiary, document's own beneficiary statement captured, verbatim rationale, one shared result gate (coverage and ratings are not results)
MODEL_TAG <- gsub("[^a-z0-9]+", "-", tolower(MODEL))
REPLAY <- Sys.getenv("EXTRACT_REPLAY", "")
# .Renviron lives in the OneDrive-redirected Documents folder; a shell that
# overrides HOME (e.g. Git Bash) makes R miss it — load it explicitly
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"),
              file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(p)) { readRenviron(p); break }
stopifnot("OPENAI_API_KEY not set" = nzchar(Sys.getenv("OPENAI_API_KEY")) || nzchar(REPLAY))

args <- commandArgs(trailingOnly = TRUE)
if (length(args) == 1 && grepl("\\.csv$", args[1])) {
  mf <- read.csv(args[1], stringsAsFactors = FALSE)
  mf[is.na(mf)] <- ""
  PDFS <- mf$pdf; FOCUS <- mf$focus; PCODE <- mf$project_code
  FAMILY <- if ("family" %in% names(mf)) mf$family else rep("", nrow(mf))
} else {
  stopifnot("give a manifest CSV or PDF path(s)" = length(args) > 0)
  PDFS <- args; FOCUS <- rep("", length(PDFS)); PCODE <- rep("", length(PDFS))
  FAMILY <- rep("", length(PDFS))
}

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
OUT_DIR <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction", "interventions"))
source(file.path(REPO, "R", "00_shared", "paths.R"))          # safe_name(): project codes are not filename-safe
source(file.path(REPO, "R", "00_shared", "llm_retry.R"))      # llm_try(): a failed call is tried again (19 Nov 2026)
source(file.path(REPO, "R", "00_shared", "clean_fields.R"))
source(file.path(REPO, "R", "00_shared", "rf_table.R"))       # the same table reader as the general pass
RAW_DIR <- file.path(OUT_DIR, "raw")
dir.create(RAW_DIR, recursive = TRUE, showWarnings = FALSE)

MAX_CHARS <- 600000
digest_path <- function(x) sprintf("%08x", sum(utf8ToInt(x) * seq_along(utf8ToInt(x)) %% 97))

read_doc <- function(path) {
  if (nchar(path) > 250) {   # Windows long-path workaround (OneDrive depth)
    short <- file.path(tempdir(), paste0("x", substr(digest_path(path), 1, 8), ".pdf"))
    ok <- suppressWarnings(file.copy(paste0("\\\\?\\", gsub("/", "\\\\", path)),
                                     short, overwrite = TRUE))
    if (!ok) ok <- file.copy(path, short, overwrite = TRUE)
    stopifnot("could not copy long-path PDF" = ok)
    path <- short
  }
  pages <- pdf_text(path)
  list(pages = pages, n_pages = length(pages), local_path = path)
}

# ---- document families: the same modules as extract_verbatim.R (pages kept
# in a long document, results-table pages, notes per family), from
# 00_shared/family_modules.R
source(file.path(REPO, "R", "00_shared", "doc_families.R"))
source(file.path(REPO, "R", "00_shared", "family_modules.R"))

build_doc_text <- function(pages, sel) {
  txt <- paste0("[page ", which(sel), "]\n", pages[sel], collapse = "\n\n")
  if (nchar(txt) > MAX_CHARS) {
    txt <- paste0(substr(txt, 1, round(MAX_CHARS * 0.7)), "\n...[clipped]...\n",
                  substr(txt, nchar(txt) - round(MAX_CHARS * 0.3) + 1, nchar(txt)))
  }
  txt
}

# The system prompt, the two tasks and their answer forms are in
# 00_shared/prompts_extraction.R (20 Nov 2026), with the prompts of the main
# pass and the reading step. The fields of the forms are those of int-v1.7.
source(file.path(REPO, "R", "00_shared", "prompts_extraction.R"))
GROUPS <- int_groups()

# ------------------------------------------------------- junk gates (code) --
word_count <- function(x) lengths(gregexpr("\\S+", x)) * nzchar(trimws(x))

# ---- location-name hygiene (v1.2) -------------------------------------------
# "Sofala bank (Mozambique)" -> "Sofala bank"; "20 pilot villages (5 each)" is
# a description, not a place, and is dropped. Composite strings defeated both
# the registry matcher and the fact-check in v1.1.
clean_one_loc <- function(x) {
  x <- trimws(gsub("\\s+", " ", x))
  x <- sub("\\s*\\([^)]*\\)\\s*$", "", x)            # trailing parenthetical
  x <- gsub("\\s*\\([^)]*\\)", " ", x)               # any other parenthetical
  x <- sub("^(the)\\s+", "", x, ignore.case = TRUE)
  x <- trimws(gsub("\\s+", " ", x))
  # a leading count means this is a description of a group, not a place name
  if (grepl("^[0-9]+\\s", x) && grepl("village|site|district|communit|school|group",
                                      x, ignore.case = TRUE)) return("")
  x
}
clean_loc_names <- function(s) {
  if (!nzchar(s)) return(s)
  parts <- vapply(trimws(strsplit(s, ";")[[1]]), clean_one_loc, character(1), USE.NAMES = FALSE)
  parts <- parts[nzchar(parts)]
  if (!length(parts)) return("")
  paste(unique(parts), collapse = "; ")
}

# One row per RESULT, the intervention repeated on each of its rows; an
# intervention with no result keeps one row with empty result fields (template
# step 6). A figure the shared gate rejects, or that is not an achieved value,
# is not a result: it is removed and recorded in row_flags of its intervention.
INT_FIELDS <- c("intervention_stated", "intervention_quote", "intervention_page", "locations",
  "countries", "subsector_stated", "rationale_climate", "rationale_nonclimate", "rationale_stated",
  "rationale_page", "target_beneficiary_stated", "target_beneficiary_page", "GESI_stated",
  "GESI_groups", "GESI_page")
RES_FIELDS <- c("result_stated", "result_quote", "value", "value_qualifier", "unit_stated",
  "baseline", "target", "year", "value_type", "category", "disaggregated",
  "methodology_stated", "evidence_source_stated", "page")
# The results of the general pass for the documents of this run, when they
# exist: session1_results_<stamp>.csv sits in the run folder, one level above
# this extractor's own folder. NULL when there is none (the pass then extracts
# results itself, as int-v1.0 did).
S1_RES <- local({
  f <- Sys.getenv("S1_RESULTS_CSV", "")
  if (!nzchar(f)) {
    cand <- unlist(lapply(c(dirname(OUT_DIR), OUT_DIR), function(d)
      list.files(d, "^session1_results_.*\\.csv$", full.names = TRUE)))
    if (length(cand)) f <- cand[order(file.mtime(cand), decreasing = TRUE)][1]
  }
  if (!nzchar(f) || !file.exists(f)) return(NULL)
  x <- tryCatch(read.csv(f, stringsAsFactors = FALSE, colClasses = "character"), error = function(e) NULL)
  if (is.null(x) || !nrow(x) || !"result_no_doc" %in% names(x)) return(NULL)
  x[is.na(x)] <- ""
  for (cc in c("project_code_hint", "component", "metric_stated", "result_quote", "unit_stated", "value", "page"))
    if (!cc %in% names(x)) x[[cc]] <- ""
  cat("results of the general pass:", f, "(", nrow(x), "results )\n")
  x
})
fold_interventions <- function(res, meta) {
  il <- res$interventions
  if (is.null(il)) il <- list()
  if (is.data.frame(il)) il <- lapply(seq_len(nrow(il)), function(i) as.list(il[i, ]))
  g <- function(r, f) { v <- r[[f]]; if (is.null(v) || !length(v) || (length(v) == 1 && is.na(v[1]))) "" else trimws(as.character(v[1])) }
  il <- Filter(function(r) nzchar(g(r, "intervention_stated")), il)
  if (!length(il)) return(NULL)
  out <- list()
  for (k in seq_along(il)) {
    r <- il[[k]]
    iv <- setNames(lapply(INT_FIELDS, function(f) g(r, f)), INT_FIELDS)
    iv$locations <- clean_loc_names(iv$locations)
    rl <- r$results
    # a nested array arrives as a list-column: one row of the interventions
    # table holds its results as list(<data frame>), so unwrap it first, or only
    # the first result is read and the others vanish without a trace
    while (is.list(rl) && !is.data.frame(rl) && length(rl) == 1 && is.list(rl[[1]]) &&
           (is.data.frame(rl[[1]]) || is.null(names(rl[[1]])) || !"value" %in% names(rl[[1]]))) rl <- rl[[1]]
    if (is.data.frame(rl)) rl <- lapply(seq_len(nrow(rl)), function(i) as.list(rl[i, ]))
    if (is.null(rl)) rl <- list()
    flags <- character(0)
    keep <- list()
    for (x in rl) {
      vt <- tolower(g(x, "value_type"))
      why <- if (nzchar(g(x, "value"))) result_reject_reason(g(x, "value"), g(x, "unit_stated"), g(x, "result_stated")) else ""
      if (!nzchar(why) && nzchar(vt) && vt != "achieved") why <- paste0("not an achieved value (", vt, ")")
      if (!nzchar(g(x, "value")) && !nzchar(g(x, "result_stated"))) why <- "empty"
      if (!nzchar(why) && !nzchar(g(x, "value"))) {
        qt <- tolower(paste(g(x, "result_quote"), g(x, "result_stated")))
        if (nchar(trimws(g(x, "result_quote"))) < 15) why <- "a result without a number needs an exact quote"
        else if (grepl("\\b(will|would|planned|is expected|are expected|to be (built|established|developed|completed)|aims? to|ongoing|under way|in progress|recommend)\\b", qt))
          why <- "reads as a plan or an activity under way, not an achievement"
      }
      if (nzchar(why)) { flags <- c(flags, paste0(substr(g(x, "result_stated"), 1, 50), " dropped: ", why)); next }
      keep[[length(keep) + 1L]] <- x
    }
    if (any(word_count(c(iv$intervention_stated, iv$subsector_stated)) > 60)) flags <- c(flags, "OVER 50 WORDS")
    base <- c(list(intervention_no = as.character(k)), iv)
    # results handed over by the general pass and assigned to this intervention:
    # one row each, carrying only the number; the result itself is read from
    # session1_results at harmonisation, so it exists once
    refs <- suppressWarnings(as.integer(unlist(r$result_refs)))
    refs <- unique(refs[!is.na(refs) & refs > 0])
    for (rn in refs)
      out[[length(out) + 1L]] <- as.data.frame(c(base, setNames(as.list(rep("", length(RES_FIELDS))), RES_FIELDS),
        list(result_no = "", s1_result_no = as.character(rn), row_flags = paste(flags, collapse = "; "))),
        stringsAsFactors = FALSE, check.names = FALSE)
    if (!length(keep) && length(refs)) next
    if (!length(keep)) {
      out[[length(out) + 1L]] <- as.data.frame(c(base, setNames(as.list(rep("", length(RES_FIELDS))), RES_FIELDS),
        list(result_no = "", row_flags = paste(flags, collapse = "; "))), stringsAsFactors = FALSE, check.names = FALSE)
      next
    }
    for (m in seq_along(keep)) {
      x <- keep[[m]]
      rv <- setNames(lapply(RES_FIELDS, function(f) g(x, f)), RES_FIELDS)
      for (vf in c("value", "baseline", "target")) if (nzchar(rv[[vf]])) rv[[vf]] <- clean_number(rv[[vf]])$value
      if (nzchar(rv$value)) rv$unit_stated <- clean_unit(rv$unit_stated, rv$value)
      y <- regmatches(rv$year, regexpr("(19|20)[0-9]{2}", rv$year)); rv$year <- if (length(y)) y else ""
      out[[length(out) + 1L]] <- as.data.frame(c(base, rv,
        list(result_no = as.character(m), row_flags = paste(flags, collapse = "; "))),
        stringsAsFactors = FALSE, check.names = FALSE)
    }
  }
  df <- dplyr::bind_rows(out)
  if (!"s1_result_no" %in% names(df)) df$s1_result_no <- ""
  df$s1_result_no[is.na(df$s1_result_no)] <- ""
  for (m in names(meta)) df[[m]] <- meta[[m]]
  df$intervention_notes <- if (is.null(res$intervention_notes)) "" else as.character(res$intervention_notes)
  df
}

fold_locations <- function(res, meta) {
  ll <- res$locations
  if (is.null(ll)) ll <- list()
  if (is.data.frame(ll)) ll <- lapply(seq_len(nrow(ll)), function(i) as.list(ll[i, ]))
  if (!length(ll)) return(NULL)
  g <- function(r, f) { v <- r[[f]]; if (is.null(v) || !length(v) || is.na(v[1])) "" else as.character(v[1]) }
  df <- do.call(rbind, lapply(ll, function(r) data.frame(
    location_name = clean_one_loc(g(r, "name")), level_stated = g(r, "level_stated"),
    country = g(r, "country"), page = g(r, "page"), stringsAsFactors = FALSE)))
  df <- df[nzchar(df$location_name), , drop = FALSE]
  df <- df[!duplicated(tolower(paste(df$location_name, df$country))), , drop = FALSE]
  for (m in names(meta)) df[[m]] <- meta[[m]]
  df$enumeration_notes <- if (is.null(res$enumeration_notes)) "" else as.character(res$enumeration_notes)
  # the document's own beneficiary statement travels with the enumeration so
  # Session 2 can fill a row from real evidence instead of from sibling rows
  df$project_beneficiary_stated <- if (is.null(res$project_beneficiary_stated)) "" else
    as.character(res$project_beneficiary_stated)
  df$project_beneficiary_page <- if (is.null(res$project_beneficiary_page)) "" else
    as.character(res$project_beneficiary_page)
  df
}

# ------------------------------------------------ verbatim fact-check (code) --
norm_txt <- function(x) {
  # \u escapes, not literal characters: the source file is read in the system
  # locale, so literal smart quotes here silently failed to match and iconv
  # then turned the apostrophe into digits ("Cote d209Ivoire")
  x <- gsub("[\u2018\u2019\u201c\u201d]", " ", x)
  x <- gsub("[\u2013\u2014]", "-", x)
  # fold accents before lowering: "Cote d'Ivoire" must match either spelling
  x <- iconv(x, "UTF-8", "ASCII//TRANSLIT", sub = " ")
  x <- tolower(x)
  x <- gsub("[^a-z0-9]+", " ", x)
  trimws(x)
}
norm_num <- function(x) gsub("[^0-9]", "", x)

check_value <- function(value, page_cited, pages_txt) {
  # a cell may still hold several numbers; check each part separately
  parts <- trimws(strsplit(as.character(value), ";")[[1]])
  parts <- parts[nzchar(parts)]
  if (length(parts) > 1) {
    st <- vapply(parts, check_value, character(1), page_cited, pages_txt,
                 USE.NAMES = FALSE)
    st <- st[st != "skipped"]
    if (!length(st)) return("skipped")
    if (all(st == "verified")) return("verified")
    if (any(st == "NOT FOUND")) return("NOT FOUND (part)")
    return("found_other_page")
  }
  v <- norm_num(value)
  if (!nzchar(v) || nchar(v) < 2) return("skipped")
  p <- suppressWarnings(as.integer(page_cited))
  cited <- if (!is.na(p)) max(1, p - 1):min(length(pages_txt), p + 1) else integer(0)
  hay <- norm_num(paste(pages_txt[cited], collapse = " "))
  if (nzchar(hay) && grepl(v, hay, fixed = TRUE)) return("verified")
  if (grepl(v, norm_num(paste(pages_txt, collapse = " ")), fixed = TRUE))
    return("found_other_page")
  "NOT FOUND"
}
check_name <- function(name, pages_txt) {
  hay <- norm_txt(paste(pages_txt, collapse = " "))
  n <- norm_txt(name)
  if (!nzchar(n) || nchar(n) < 3) return("skipped")
  if (grepl(n, hay, fixed = TRUE)) return("verified")
  # a composite string ("Sofala Bank (Mozambique)", "A and B") is verified when
  # each of its named parts is in the document; v1.1 reported these as misses
  parts <- unlist(strsplit(name, "\\(|\\)|;|,| and | et "))
  parts <- trimws(parts); parts <- parts[nchar(parts) >= 4]
  parts <- vapply(parts, norm_txt, character(1), USE.NAMES = FALSE)
  parts <- parts[nchar(parts) >= 4]
  if (length(parts) >= 1 &&
      all(vapply(parts, function(p) grepl(p, hay, fixed = TRUE), logical(1))))
    return("verified (composite)")
  "NOT FOUND"
}
# rationale_stated must be the document's own words: exact string match on the
# cited page, not the looser token coverage used for the paraphrase fields
check_quote <- function(txt, page_cited, pages_txt) {
  q <- norm_txt(txt)
  if (!nzchar(q) || nchar(q) < 12) return("skipped")
  p <- suppressWarnings(as.integer(page_cited))
  cited <- if (!is.na(p)) max(1, p - 1):min(length(pages_txt), p + 1) else integer(0)
  hay <- norm_txt(paste(pages_txt[cited], collapse = " "))
  if (nzchar(hay) && grepl(q, hay, fixed = TRUE)) return("verified")
  if (grepl(q, norm_txt(paste(pages_txt, collapse = " ")), fixed = TRUE))
    return("found_other_page")
  # a quote joined from two passages with ' ... ' is checked part by part
  parts <- trimws(strsplit(as.character(txt), "\\s*\\.{3}\\s*")[[1]])
  parts <- parts[nchar(parts) >= 12]
  if (length(parts) > 1) {
    hay_all <- norm_txt(paste(pages_txt, collapse = " "))
    if (all(vapply(parts, function(p2) grepl(norm_txt(p2), hay_all, fixed = TRUE),
                   logical(1)))) return("verified (joined quotes)")
  }
  "NOT VERBATIM"
}
# *_stated fields are quote-or-paraphrase: check token coverage on cited page
check_paraphrase <- function(txt, page_cited, pages_txt) {
  q <- norm_txt(txt)
  if (!nzchar(q) || nchar(q) < 12) return("skipped")
  p <- suppressWarnings(as.integer(page_cited))
  cited <- if (!is.na(p)) max(1, p - 1):min(length(pages_txt), p + 1) else integer(0)
  hay <- norm_txt(paste(pages_txt[cited], collapse = " "))
  tok <- strsplit(q, " ")[[1]]; tok <- tok[nchar(tok) > 3]
  if (length(tok) < 3) return("skipped")
  cov <- mean(vapply(tok, function(t) grepl(t, hay, fixed = TRUE), logical(1)))
  if (cov >= 0.85) "verified"
  else {
    hay_all <- norm_txt(paste(pages_txt, collapse = " "))
    cov_all <- mean(vapply(tok, function(t) grepl(t, hay_all, fixed = TRUE), logical(1)))
    if (cov_all >= 0.85) "found_other_page"
    else if (cov_all >= 0.55) "paraphrase (partial tokens)"
    else "NOT FOUND"
  }
}

verify_doc <- function(rows_df, locs_df, pages_txt, doc) {
  v <- list()
  add <- function(item, status) v[[length(v) + 1]] <<- data.frame(
    document = doc, item = item, status = status, stringsAsFactors = FALSE)
  if (!is.null(locs_df)) for (i in seq_len(nrow(locs_df)))
    add(paste0("location: ", substr(locs_df$location_name[i], 1, 40)),
        check_name(locs_df$location_name[i], pages_txt))
  if (!is.null(rows_df)) {
    rows_df$value_check <- rows_df$quote_check <- rows_df$intervention_check <- rows_df$rationale_check <- ""
    seen_iv <- character(0)
    for (i in seq_len(nrow(rows_df))) {
      if (!rows_df$intervention_no[i] %in% seen_iv) {
        seen_iv <- c(seen_iv, rows_df$intervention_no[i])
        for (nm in strsplit(rows_df$locations[i], ";\\s*")[[1]])
          if (nzchar(nm) && tolower(nm) != "unspecified")
            add(paste0("intervention_", rows_df$intervention_no[i], " loc: ", substr(nm, 1, 30)), check_name(nm, pages_txt))
      }
      st <- check_quote(rows_df$intervention_quote[i], rows_df$intervention_page[i], pages_txt)
      if (st == "skipped") st <- check_paraphrase(rows_df$intervention_stated[i], rows_df$intervention_page[i], pages_txt)
      rows_df$intervention_check[i] <- st
      rq <- paste(Filter(nzchar, c(rows_df$rationale_climate[i], rows_df$rationale_nonclimate[i], rows_df$rationale_stated[i])), collapse = " ... ")
      if (nzchar(rq)) rows_df$rationale_check[i] <- check_quote(rq, rows_df$rationale_page[i], pages_txt)
      if (nzchar(rows_df$value[i])) {
        rows_df$value_check[i] <- check_value(rows_df$value[i], rows_df$page[i], pages_txt)
        add(paste0("row_", i, " value: ", rows_df$value[i]), rows_df$value_check[i])
      }
      if (nzchar(rows_df$result_quote[i])) rows_df$quote_check[i] <- check_quote(rows_df$result_quote[i], rows_df$page[i], pages_txt)
    }
    assign("rows_checked", rows_df, envir = parent.frame())
  }
  do.call(rbind, v)
}

# -------------------------------------------------------------- extraction --
extract_doc <- function(pdf_path, focus = "", pcode = "", family = "", groups = GROUPS) {
  doc_name <- tools::file_path_sans_ext(basename(pdf_path))
  cat("\n==", if (nzchar(pcode)) paste0(pcode, " · "), doc_name, "==\n")
  doc <- read_doc(pdf_path)
  module <- module_for(doc$pages, family)
  fam <- module$family
  sel <- select_pages(doc$pages, module, focus)
  doc$text <- build_doc_text(doc$pages, sel)
  cat("  pages:", doc$n_pages, "| family:", fam, "| pages used:", sum(sel),
      "| chars:", nchar(doc$text),
      if (nzchar(focus)) paste0("| focus: ", focus), "\n")

  meta <- list(project_code_hint = pcode, document = basename(pdf_path),
               model = MODEL, prompt_version = PROMPT_VERSION,
               run_date = format(Sys.Date()))
  # prompts_extraction.R: one system prompt for both calls; the user turn is
  # the document, then what earlier calls and the code found, then the task
  sys_int <- int_system(module$label, module$traps)
  raw <- list()
  for (gname in names(groups)) {
    g <- groups[[gname]]
    # the family says where results tables, components and site lists sit
    fam_note <- paste(Filter(function(x) !is.null(x) && nzchar(x),
                             list(module$notes$results, module$notes$geography)), collapse = " ")
    ctx0 <- character(0)
    # ---- coverage injection (v1.2): the enumeration pass already found the
    # places; without this the row pass silently covered only a third of them.
    if (gname == "interventions" && !is.null(raw$locations)) {
      enum <- raw$locations$locations
      if (is.data.frame(enum)) enum <- lapply(seq_len(nrow(enum)), function(i) as.list(enum[i, ]))
      nm <- vapply(enum, function(e) {
        v <- e$name; if (is.null(v) || !length(v) || is.na(v[1])) "" else trimws(as.character(v[1]))
      }, character(1))
      ct <- vapply(enum, function(e) {
        v <- e$country; if (is.null(v) || !length(v) || is.na(v[1])) "" else trimws(as.character(v[1]))
      }, character(1))
      keepn <- nzchar(nm) & !duplicated(tolower(paste(nm, ct)))
      if (any(keepn)) {
        cat("  coverage   ", sum(keepn), "enumerated location(s) injected\n")
        ctx0 <- c(ctx0, ctx_locations(nm[keepn], ct[keepn]))   # the rule that goes with it is in the task
      }
    }
    if (gname == "interventions" && !is.null(S1_RES)) {
      mine <- S1_RES[S1_RES$document == basename(pdf_path) &
                     (!nzchar(pcode) | S1_RES$project_code_hint == pcode), , drop = FALSE]
      if (nrow(mine)) {
        lst <- sprintf("[R%s] %s%s | %s | p. %s%s", mine$result_no_doc,
          ifelse(nzchar(mine$value), mine$value, "(no number)"),
          ifelse(nzchar(mine$unit_stated), paste0(" ", mine$unit_stated), ""),
          substr(ifelse(nzchar(mine$metric_stated), mine$metric_stated, mine$result_quote), 1, 140), mine$page,
          ifelse(nzchar(mine$component), paste0(" | ", substr(mine$component, 1, 60)), ""))
        cat("  results    ", nrow(mine), "result(s) from the general pass handed over for assignment\n")
        ctx0 <- c(ctx0, ctx_results(lst))
      }
    }
    t0 <- Sys.time()
    res <- if (nzchar(REPLAY)) tryCatch({
      rf <- file.path(REPLAY, paste0("s1int_", if (nzchar(pcode)) paste0(safe_name(pcode), "_") else "",
                                     substr(doc_name, 1, 55), "_", gname, ".json"))
      if (!file.exists(rf)) stop("no saved answer for this group (", basename(rf), ")")
      jsonlite::read_json(rf, simplifyVector = TRUE)
    }, error = function(e) e) else llm_try(function() {
      chat <- chat_openai(model = MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = sys_int)
      imgs <- list(); ctx <- ctx0
      if (gname == "interventions") {
        rfp_all <- rf_pages(doc$pages, module)
        # the family's results table read AS A TABLE, columns named (protocol
        # 7, step 7: the same table reader for every pass), so a baseline or
        # a target is never taken for the achieved value
        tbl <- if (is.null(module$rf$anchors)) character(0) else
          tryCatch(rf_tables(doc$local_path, rfp_all, anchors = module$rf$anchors),
                   error = function(e) character(0))
        if (length(tbl)) {
          cat("  rf-table   ", length(tbl), "indicator row(s) with named columns\n")
          ctx <- c(ctx, ctx_table(tbl, isTRUE(module$rf$names_may_shift)))
        }
        rfp <- if (isTRUE(module$rf$vision)) rfp_all else integer(0)
        for (p in rfp) {
          png <- file.path(tempdir(), paste0("rfl_", substr(digest_path(pdf_path), 1, 8),
                                             "_", p, ".png"))
          okp <- tryCatch({ pdftools::pdf_convert(doc$local_path, format = "png",
                            pages = p, filenames = png, dpi = 110, verbose = FALSE); TRUE },
                          error = function(e) FALSE)
          if (okp) imgs[[length(imgs) + 1]] <- content_image_file(png, resize = "none")
        }
        if (length(imgs)) {
          cat("  rf-vision  ", length(imgs), "table page(s) attached [page",
              rfp[1], "onward]\n")
          ctx <- c(ctx, ctx_images(rfp[seq_along(imgs)]))
        }
      }
      prompt <- int_user(doc$text, gname, focus, fam_note, ctx)
      if (length(imgs)) do.call(chat$chat_structured,
                                c(list(prompt), imgs, list(type = g$type)))
      else chat$chat_structured(prompt, type = g$type)
    }, label = gname)
    secs <- round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1)
    if (inherits(res, "error")) {
      warning(gname, " failed: ", conditionMessage(res))
      cat(sprintf("  %-14s FAILED (%ss): %s\n", gname, secs,
                  substr(conditionMessage(res), 1, 80)))
      next
    }
    cat(sprintf("  %-14s ok (%ss)\n", gname, secs))
    raw[[gname]] <- res
    if (!nzchar(REPLAY)) write_json(res, file.path(RAW_DIR, paste0("s1int_", if (nzchar(pcode)) paste0(safe_name(pcode), "_") else "", substr(doc_name, 1, 55),
               "_", gname, ".json")), auto_unbox = TRUE, pretty = TRUE)   # safe_name(): a corpus project code carries a "source:" prefix and a colon cannot go in a Windows path
  }
  rows_df <- if (!is.null(raw$interventions)) fold_interventions(raw$interventions, meta) else NULL
  locs_df <- if (!is.null(raw$locations)) fold_locations(raw$locations, meta) else NULL
  cat("  interventions:", if (is.null(rows_df)) 0 else length(unique(rows_df$intervention_no)),
      "| rows:", if (is.null(rows_df)) 0 else nrow(rows_df),
      "| locations enumerated:", if (is.null(locs_df)) 0 else nrow(locs_df), "\n")
  rows_checked <- rows_df
  ver <- tryCatch(verify_doc(rows_df, locs_df, doc$pages, basename(pdf_path)),
                  error = function(e) { warning("verify failed: ", conditionMessage(e)); NULL })
  list(rows = rows_checked, locations = locs_df, verify = ver)
}

if (MODE == "probe") GROUPS <- GROUPS["locations"]

out  <- Map(extract_doc, PDFS, FOCUS, PCODE, FAMILY)
rows <- dplyr::bind_rows(Filter(Negate(is.null), lapply(out, `[[`, "rows")))
locs <- dplyr::bind_rows(Filter(Negate(is.null), lapply(out, `[[`, "locations")))
vers <- do.call(rbind, Filter(Negate(is.null), lapply(out, `[[`, "verify")))

stamp <- paste0(MODEL_TAG, "_", format(Sys.time(), "%Y%m%d_%H%M"))
if (nrow(rows)) {
  f <- file.path(OUT_DIR, paste0("s1int_rows_", stamp, ".csv"))
  write_csv(rows, f); cat("\nwritten:", f, "(", nrow(rows), "rows )\n")
}
if (nrow(locs)) {
  f <- file.path(OUT_DIR, paste0("s1int_locations_", stamp, ".csv"))
  write_csv(locs, f); cat("written:", f, "(", nrow(locs), "locations )\n")
}
if (!is.null(vers)) {
  f <- file.path(OUT_DIR, paste0("verify_int_", stamp, ".csv"))
  write_csv(vers, f)
  cat("verification report:", f, "\nverification summary:\n")
  print(table(vers$status))
}

# The API's own token counts for this session, so the cost of a run is measured
# and not estimated (17 Nov 2026). catalogues/run_costs.csv is filled from these.
local({
  tu <- tryCatch(ellmer::token_usage(), error = function(e) NULL)
  if (is.data.frame(tu) && nrow(tu)) {
    uf <- file.path(OUT_DIR, paste0("token_usage_interventions_", format(Sys.time(), "%Y%m%d_%H%M"), ".csv"))
    utils::write.csv(tu, uf, row.names = FALSE)
    cat("token usage:", uf, "\n")
  }
})
