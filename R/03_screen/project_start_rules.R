# project_start_rules.R - the rules that find when a project STARTED, from
# the text of one of its documents. Shared by R/03_screen/find_project_start.R
# (which runs them over the corpus) and R/08_quality/test_regressions.R (which
# pins the cases that went wrong). Screening v2, 16 Nov 2026: a project must
# have started in 2015 or later; start = effectiveness, entry into force or
# start of implementation.
#
# Needs read_docx_text() from R/03_screen/screen_text.R for .docx files.

START_MIN <- 2015
## ---- 2-4. what the document itself says -------------------------------------
# First version (16 Nov 2026, morning) searched the whole document for loose
# wording such as "started in" and "launched", and ruled the PARSACC final
# evaluation "2015 or later" from a sentence about ANOTHER project ("DIMS,
# which started in 2018"). A long report mentions many projects. So a date is
# now taken only from:
#   a. a structured label followed at once by a date ("Effectiveness Date:
#      24-Mar-2014"), and only in the opening pages, where the project's own
#      basic data sit;
#   b. the World Bank table row "Approval  Effectiveness  MTR Review ...",
#      whose dates sit on the next line in that order;
#   c. a sentence about THE project's own start or duration ("this project
#      started on ...", "initial duration of four years (2014-2018)").
YEAR <- "(19[89][0-9]|20[0-3][0-9])"
HEAD_PAGES <- 12
START_LABEL <- paste0(
  "(effectiveness date|date of effectiveness|effective date|effectiveness|",
  "date of entry into force|entry into force|date d.entr[ée]e en vigueur|entr[ée]e en vigueur|",
  "date de mise en vigueur|mise en vigueur|",
  "(actual |project |implementation |programme )?start(ing)? date|date of (project )?start|",
  "commencement date|date of commencement|date de d[ée]marrage|date de d[ée]but|",
  "date of first disbursement|first disbursement date|date du premier d[ée]caissement|",
  "implementation start|project start)")
APPROVAL_LABEL <- paste0(
  "(approval date|date of approval|board approval( date)?|date approved|",
  "date d.approbation|ceo endorsement( date)?|date of signature|signature date|",
  "signing date|date de signature)")
# what may stand between a label and its date: a colon, spaces, a short date
DATEISH <- "^[ :.\\-]{0,6}(\\(?actual\\)?[ :]{0,3})?[0-9A-Za-zéû/.,\\- ]{0,22}?"
OWN_START <- paste0(
  "((the|this|le|ce) (project|programme|program|projet)[^.;]{0,50}",
  "(started|commenced|began|was launched|became effective|a d[ée]marr[ée]|a [ée]t[ée] lanc[ée])",
  "[^.;0-9]{0,30}[0-9A-Za-zéû/., ]{0,14}?", YEAR, ")")
OWN_PERIOD <- paste0(
  "((duration of|dur[ée]e (initiale )?de|implementation period|project period|",
  "period of implementation|p[ée]riode d.ex[ée]cution|implemented from|implemented between)",
  "[^.;0-9]{0,40}\\(?", YEAR, "\\s*(-|–|to|and|[àa]|au|et)\\s*", YEAR, ")")

doc_pages <- function(path) {
  ext <- tolower(tools::file_ext(path))
  if (ext == "pdf") return(tryCatch(pdftools::pdf_text(path), error = function(e) character(0)))
  if (ext == "docx") {
    t <- tryCatch(read_docx_text(path), error = function(e) "")
    if (!nzchar(t)) return(character(0))
    # a .docx has no pages: cut it into blocks so "the opening pages" means something
    starts <- seq(1, nchar(t), by = 3000)
    return(substring(t, starts, pmin(starts + 2999, nchar(t))))
  }
  character(0)
}

labelled <- function(ln, label, kind, page) {
  out <- list()
  m <- gregexpr(label, ln, ignore.case = TRUE, perl = TRUE)[[1]]
  if (m[1] < 0) return(out)
  for (k in seq_along(m)) {
    after <- substr(ln, m[k] + attr(m, "match.length")[k], m[k] + attr(m, "match.length")[k] + 34)
    hit <- regmatches(after, regexpr(paste0(DATEISH, YEAR), after, perl = TRUE))
    if (!length(hit)) next
    # the text before the year must not run into another label's value
    if (grepl("closing|completion|cl[ôo]ture|ach[èe]vement|planned|expected|original|pr[ée]vu",
              hit, ignore.case = TRUE)) next
    # nor be a planned date: "Expected start date: February 2012" is what was
    # intended, not what happened (found in the regression cases, 16 Nov 2026)
    before <- substr(ln, max(1, m[k] - 22), m[k] - 1)
    if (grepl("(planned|expected|original|estimated|anticipated|initial|pr[ée]vue?|th[ée]orique)\\s*$",
              before, ignore.case = TRUE)) next
    y <- as.integer(sub(paste0(".*", YEAR, "$"), "\\1", hit))
    out[[length(out) + 1]] <- data.frame(kind = kind, year = y, page = page,
      line = substr(trimws(gsub("[[:space:]]+", " ", ln)), 1, 170), stringsAsFactors = FALSE)
  }
  out
}

find_dates <- function(pages) {
  out <- list()
  for (p in seq_along(pages)) {
    lines <- strsplit(pages[p], "\n", fixed = TRUE)[[1]]
    lines <- lines[nzchar(trimws(lines))]
    for (i in seq_along(lines)) {
      ln <- lines[i]
      if (p <= HEAD_PAGES) {
        out <- c(out, labelled(ln, START_LABEL, "start", p), labelled(ln, APPROVAL_LABEL, "approval", p))
        # the World Bank ICR table: header row, then the dates in the same order
        if (grepl("approval\\s+effectiveness", ln, ignore.case = TRUE) && i < length(lines)) {
          ys <- as.integer(regmatches(lines[i + 1], gregexpr(YEAR, lines[i + 1]))[[1]])
          row <- substr(trimws(gsub("[[:space:]]+", " ", paste(ln, "/", lines[i + 1]))), 1, 170)
          # The two dates are approval and effectiveness, but which column a
          # PDF's text layer puts first is not reliable (P111669 prints
          # "31-May-2011 01-Dec-2009" and says elsewhere it became effective
          # in September 2011). So both count as start evidence: the project
          # is ruled on only when both fall on the same side of 2015.
          if (length(ys) >= 2) for (yy in ys[1:2])
            out[[length(out) + 1]] <- data.frame(kind = "start", year = yy, page = p, line = row, stringsAsFactors = FALSE)
        }
      }
      # the project's own start or duration, wherever the document says it
      two <- paste(ln, if (i < length(lines)) trimws(lines[i + 1]) else "")
      for (rx in c(OWN_START, OWN_PERIOD)) {
        m <- regmatches(two, regexpr(rx, two, ignore.case = TRUE, perl = TRUE))
        if (!length(m)) next
        if (regexpr(rx, ln, ignore.case = TRUE, perl = TRUE) < 0 &&
            regexpr(substr(m, 1, 12), ln, fixed = TRUE) < 0) next   # starts on this line
        y <- as.integer(regmatches(m, regexpr(YEAR, m)))
        out[[length(out) + 1]] <- data.frame(kind = "start", year = y, page = p,
          line = substr(trimws(gsub("[[:space:]]+", " ", m)), 1, 170), stringsAsFactors = FALSE)
      }
    }
  }
  if (length(out)) unique(do.call(rbind, out)) else
    data.frame(kind = character(0), year = integer(0), page = integer(0), line = character(0))
}

quote_ev <- function(d, n = 3) {
  if (!nrow(d)) return("")
  d <- d[!duplicated(paste(d$year, d$line)), ]
  paste(sprintf('%d: "%s" (p. %d)', d$year, d$line, d$page)[seq_len(min(n, nrow(d)))], collapse = " | ")
}

decide <- function(start_years, approval_years) {
  s <- start_years[!is.na(start_years)]; a <- approval_years[!is.na(approval_years)]
  if (length(s) && all(s < START_MIN))  return(c("before 2015", max(s)))
  if (length(s) && all(s >= START_MIN)) return(c("2015 or later", min(s)))
  if (!length(s) && length(a) && all(a >= START_MIN)) return(c("2015 or later", ""))
  c("check", "")
}

# One project, several documents: they must not get different answers.
project_key <- function(source, filename) {
  m <- switch(source,
    worldbank = regmatches(filename, regexpr("P[0-9]{6}", filename)),
    gef       = regmatches(filename, regexpr("^gef_[0-9]+", filename)),
    af        = regmatches(filename, regexpr("^af_[0-9A-Z]+", filename)),
    gcf       = regmatches(filename, regexpr("(FP|SAP)[0-9]{3}", filename)),
    character(0))
  if (length(m)) paste(source, m) else ""
}
