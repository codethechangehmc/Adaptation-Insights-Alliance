# find_project_start.R - when did each in-scope project START?
#
# Decision of 16 Nov 2026 (Lolita): the review covers projects that started in
# 2015 or later. Until now the window was checked on the PUBLICATION year of
# the document only, so a project that began in 2014 and was evaluated in 2019
# sat in scope (the Adaptation Fund's PARSACC in Mauritania is the one that
# showed it: approved 2012, started 14 August 2014, final evaluation dated
# September 2019).
#
# This script finds the start year for every document ruled in scope, with
# the evidence, and says what it can decide. It changes no verdict: it writes
# one decision file, which screen_rules.R then applies like the others.
#
# No model is called. A start year is taken only from where it is written:
#   1. the World Bank project catalogue (approval and effectiveness dates)
#   2. a line of the document that LABELS a date as the start: effectiveness,
#      entry into force, start date, commencement, date de demarrage, ...
#   3. a stated implementation period ("implementation period 2014-2019")
#   4. an approval date, which bounds the start from below and nothing more
#
# What "started" means here: the year the project became effective or began
# implementation, where the document or catalogue states one; the approval
# year only when nothing later is stated. A project approved in 2012 and
# started in 2014 started in 2014.
#
# Reading a date off a page is fallible, and this decides whether a document
# stays in the corpus, so the script rules only when the evidence is
# one-sided:
#   before 2015  every start-labelled date found is before 2015
#   2015 or later every start-labelled date is 2015 or later, or the project
#                was approved in 2015 or later (it cannot start before that)
#   check        anything else: nothing found, the dates disagree across the
#                line, or only an early approval is known. A person decides.
# The evidence lines are written out with their page, so every ruling can be
# checked against the document in a minute.
#
# A person's reading goes in the `start_year_confirmed` column of the output
# file and always wins; it is kept when the script is re-run.
#
#   Rscript R/03_screen/find_project_start.R            all in-scope documents
#   Rscript R/03_screen/find_project_start.R --limit 20
#   -> 07_Pipeline/catalogues/screening/decisions/project_start_years.csv

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", ".."), mustWork = TRUE)
source(file.path(REPO, "R", "00_shared", "paths.R"))
source(file.path(REPO, "R", "03_screen", "screen_text.R"))   # read_docx_text

args  <- commandArgs(trailingOnly = TRUE)
LIMIT <- if ("--limit" %in% args) as.integer(args[which(args == "--limit") + 1]) else Inf
OUT <- file.path(SCREEN_PIPE, "decisions", "project_start_years.csv")

sc <- read.csv(file.path(SCREEN_DIR, "scope_screen.csv"), stringsAsFactors = FALSE,
               colClasses = "character", encoding = "UTF-8")
sc[is.na(sc)] <- ""
# Everything that can be in the corpus after the v2 review (16 Nov 2026): in
# scope, unsure, and the documents out only because they are dated 2026,
# which the open-ended publication window lets back in.
todo <- sc[sc$verdict_ruled %in% c("in scope", "unsure") |
           grepl("timeframe: dated 2026", sc$rule_applied, fixed = TRUE) |
           grepl("^timeframe: project started", sc$rule_applied), ]
if (is.finite(LIMIT)) todo <- utils::head(todo, LIMIT)
cat("documents to date:", nrow(todo), "\n")

## ---- 1. the World Bank catalogue --------------------------------------------
wb <- read.csv(file.path(REPO, "catalogues", "worldbank", "worldbank_projects_from_docs.csv"),
               stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8")
yr <- function(x) suppressWarnings(as.integer(sub(".*((19|20)[0-9]{2}).*", "\\1", x)))
wb$approval_year  <- ifelse(grepl("(19|20)[0-9]{2}", wb$approval_date),  yr(wb$approval_date),  NA)
wb$effective_year <- ifelse(grepl("(19|20)[0-9]{2}", wb$effective_date), yr(wb$effective_date), NA)

## ---- 2-4. what the document itself says: R/03_screen/project_start_rules.R
source(file.path(REPO, "R", "03_screen", "project_start_rules.R"))

CACHE <- file.path(REPO, "outputs", "cache", "start_year_pages")
dir.create(CACHE, recursive = TRUE, showWarnings = FALSE)

res <- vector("list", nrow(todo))
for (i in seq_len(nrow(todo))) {
  r <- todo[i, ]
  path <- file.path(DOCS_ROOT, r$folder, r$filename)
  cf <- file.path(CACHE, paste0(safe_name(paste(r$source, r$filename), 150), ".rds"))
  pages <- if (file.exists(cf)) readRDS(cf) else {
    pg <- if (file.exists(path)) doc_pages(path) else character(0)
    saveRDS(pg, cf); pg
  }
  d <- find_dates(pages)
  st <- d[d$kind == "start", ]; ap <- d[d$kind == "approval", ]
  cat_note <- ""; s_years <- st$year; a_years <- ap$year; basis <- "document"
  if (r$source == "worldbank") {
    pids <- unique(regmatches(r$filename, gregexpr("P[0-9]{6}", r$filename))[[1]])
    w <- wb[wb$clean_project_id %in% pids, ]
    # the catalogue's effectiveness can precede its own approval (a scraping
    # slip on old projects): such a row is not evidence
    w <- w[!is.na(w$approval_year) & !is.na(w$effective_year) & w$effective_year >= w$approval_year, ]
    if (nrow(w)) {
      # the catalogue is the project's own record; the document is not asked
      s_years <- w$effective_year; a_years <- w$approval_year; basis <- "World Bank catalogue"
      cat_note <- paste(sprintf("%s: approved %d, effective %d", w$clean_project_id,
                                w$approval_year, w$effective_year), collapse = "; ")
    }
  }
  dec <- decide(s_years, a_years)
  why <- if (dec[1] != "check") "" else
    if (!length(pages)) "the document could not be read" else
    if (!length(s_years) && !length(a_years)) "no start or approval date found" else
    if (!length(s_years)) "only an approval before 2015 is known; the start may be later" else
    "the start dates found fall on both sides of 2015"
  res[[i]] <- data.frame(
    source = r$source, filename = r$filename, project_name = r$project_name,
    project = project_key(r$source, r$filename),
    decision = dec[1], project_start_year = dec[2], basis = if (dec[1] == "check") "" else basis,
    start_years_found = paste(sort(unique(s_years)), collapse = "; "),
    approval_years_found = paste(sort(unique(a_years)), collapse = "; "),
    catalogue = cat_note,
    start_evidence = if (basis == "document") quote_ev(st) else cat_note,
    approval_evidence = if (basis == "document") quote_ev(ap, 2) else "",
    why_check = why, start_year_confirmed = "", confirmed_by = "",
    stringsAsFactors = FALSE)
  if (i %% 50 == 0) cat("  ", i, "of", nrow(todo), "\n")
}
res <- do.call(rbind, res)

# documents of one project share one answer
for (k in setdiff(unique(res$project), "")) {
  ix <- which(res$project == k)
  if (length(ix) < 2) next
  known <- unique(res$decision[ix][res$decision[ix] != "check"])
  if (length(known) == 1) {
    src <- ix[res$decision[ix] == known][1]
    for (j in ix[res$decision[ix] == "check"]) {
      res$decision[j] <- known; res$project_start_year[j] <- res$project_start_year[src]
      res$basis[j] <- paste("same project as", res$filename[src]); res$why_check[j] <- ""
      res$start_evidence[j] <- res$start_evidence[src]
    }
  } else if (length(known) > 1) {
    res$decision[ix] <- "check"; res$project_start_year[ix] <- ""; res$basis[ix] <- ""
    res$why_check[ix] <- "documents of the same project give different start years"
  }
}

# keep what a person has already confirmed
if (file.exists(OUT)) {
  old <- read.csv(OUT, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8")
  old[is.na(old)] <- ""
  j <- match(paste(res$source, res$filename), paste(old$source, old$filename))
  keep <- !is.na(j) & nzchar(old$start_year_confirmed[j])
  res$start_year_confirmed[keep] <- old$start_year_confirmed[j[keep]]
  res$confirmed_by[keep]         <- old$confirmed_by[j[keep]]
}
write.csv(res, OUT, row.names = FALSE, fileEncoding = "UTF-8", na = "")

cat("\nwritten:", OUT, "\n")
print(table(decision = res$decision, source = res$source))
cat("\nwhy a person has to look:\n"); print(table(res$why_check[res$decision == "check"]))
