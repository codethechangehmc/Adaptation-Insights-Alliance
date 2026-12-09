##############################################################################
# narrative_candidates.R - the sentences of a document that carry a figure,
# found in code (18 Nov 2026).
#
# Four test runs on the pilot v2 projects showed that the model reads results
# tables well (80 of 91 gold results on the table pages found) and running
# text unevenly (85 of 135 found), and that two calls on the same document do
# not return the same narrative results. So the reading of the narrative
# starts in code: every sentence, bullet or table line that prints a figure is
# listed here with its page, and the model is asked to judge each one
# (extract_narrative.R). The list is the same at every run.
#
# Needs clean_fields.R (quote_numbers, value_in_quote).
##############################################################################

# lines printed on many pages (running headers and footers) are not content
.narr_repeated_lines <- function(pages) {
  key <- function(l) gsub("[0-9]+", "#", tolower(trimws(l)))
  ln <- lapply(pages, function(p) unique(key(strsplit(p, "\n", fixed = TRUE)[[1]])))
  tb <- table(unlist(ln))
  names(tb)[tb >= max(4, 0.3 * length(pages)) & nchar(names(tb)) > 3]
}

# a page that is a table of contents, a list of people or a reference list
narr_skip_page <- function(txt) {
  ln <- strsplit(txt, "\n", fixed = TRUE)[[1]]
  low <- tolower(txt)
  sum(grepl("\\.{6,}\\s*[0-9ivx]+\\s*$", ln)) >= 5 ||
    grepl("^\\s*(references|bibliography|bibliographie|list of (persons|people|documents)|liste des personnes)", trimws(low)) ||
    sum(grepl("@[a-z0-9.-]+\\.[a-z]{2,}", ln)) >= 4
}

# the figures of a sentence that could be a result: what is left once years,
# dates, numbering and cross-references are taken out
narr_content_numbers <- function(s) {
  x <- paste0(" ", s, " ")
  x <- gsub("(?i)\\b(table|tableau|figure|fig\\.|annex|annexe|appendix|box|encadr.|section|chapter|chapitre|component|composante|output|outcome|produit|effet|indicator|indicateur|pdo|iri|para\\.?|paragraph|page|p\\.|pp\\.|phase|objective|objectif|activity|activit.|no\\.|n\u00b0|art\\.?|article|sdg|odd|pillar|volume|vol\\.|lot|result|r.sultat)\\s*#?\\s*[0-9]+([.][0-9]+)*[a-z]?\\b", " ", x, perl = TRUE)
  x <- gsub("^\\s*\\(?[0-9]{1,3}([.][0-9]{1,2}){0,4}[.)]?\\s+", " ", x)              # paragraph or heading number
  x <- gsub("^\\s*[ivxIVX]{1,5}[.)]\\s+", " ", x)
  x <- gsub("\\b(19[5-9][0-9]|20[0-4][0-9])\\s*[-/\u2013]\\s*([0-9]{2}|19[5-9][0-9]|20[0-4][0-9])\\b", " ", x)   # 2018/19, 2015-2020
  x <- gsub("\\b[0-3]?[0-9](st|nd|rd|th|er)?\\s+(of\\s+)?(jan|feb|f.v|mar|apr|avr|may|mai|jun|juin|jul|juil|aug|ao.t|sep|oct|nov|dec|d.c)[a-z\u00e9\u00fb.]*,?(\\s+(19|20)[0-9]{2})?", " ", x, ignore.case = TRUE, perl = TRUE)
  x <- gsub("\\b(jan|feb|f.v|mar|apr|avr|may|mai|jun|juin|jul|juil|aug|ao.t|sep|oct|nov|dec|d.c)[a-z\u00e9\u00fb.]*\\s+[0-3]?[0-9],?\\s+(19|20)[0-9]{2}", " ", x, ignore.case = TRUE, perl = TRUE)
  x <- gsub("\\b[0-3]?[0-9][/.-][0-1]?[0-9][/.-](19|20)?[0-9]{2}\\b", " ", x)             # 12/03/2021
  x <- gsub("(?<![0-9.,])(19[5-9][0-9]|20[0-4][0-9])(?![0-9]|[.,][0-9])", " ", x, perl = TRUE)   # a year alone
  x <- gsub("(?<=[A-Za-z])[0-9]{1,3}\\b", " ", x, perl = TRUE)                         # footnote mark glued to a word, FP023
  x <- gsub("\\b[A-Z]{1,6}[-]?[0-9]+[A-Za-z0-9-]*\\b", " ", x)                         # codes: P154784, S152, COVID-19
  m <- regmatches(x, gregexpr("[0-9](?:[0-9.,' \u00a0\u202f]*[0-9])?", x, perl = TRUE))[[1]]
  trimws(m)
}

# a line of a table: cells set apart by runs of spaces
.narr_is_row <- function(l) lengths(regmatches(l, gregexpr("\\S\\s{3,}\\S", l))) >= 2

# The candidates of a document. pages: the text of each page (pdf_text);
# sel: the pages to read. Returns one row per candidate: id, page, text, kind.
narr_candidates <- function(pages, sel = rep(TRUE, length(pages)), max_chars = 600) {
  rep_lines <- .narr_repeated_lines(pages)
  key <- function(l) gsub("[0-9]+", "#", tolower(trimws(l)))
  out <- list()
  for (p in which(sel)) {
    if (narr_skip_page(pages[p])) next
    ln <- strsplit(pages[p], "\n", fixed = TRUE)[[1]]
    ln <- ln[!key(ln) %in% rep_lines]
    units <- character(0); kinds <- character(0); cur <- ""
    flush <- function() { if (nzchar(trimws(cur))) { units <<- c(units, cur); kinds <<- c(kinds, "text") }; cur <<- "" }
    for (l in ln) {
      t <- trimws(l)
      if (!nzchar(t)) { flush(); next }
      if (.narr_is_row(l)) { flush(); units <- c(units, t); kinds <- c(kinds, "row"); next }
      if (grepl("^([\u2022\u25cf\u25aa\u2023\u2043\u27a2\uf0b7\uf0a7o*-]\\s+|[0-9]{1,3}[.)]\\s+|\\(?[a-z ivx]{1,4}\\)\\s+)", t)) flush()   # a bullet or a numbered paragraph opens a new unit
      cur <- paste(cur, t)
    }
    flush()
    for (u in seq_along(units)) {
      txt <- gsub("\\s+", " ", trimws(units[u]))
      parts <- if (kinds[u] == "row") txt else {
        s <- strsplit(txt, "(?<=[.;?!])\\s+(?=[A-Z\u00c0-\u00dc(\u2022])", perl = TRUE)[[1]]
        # an abbreviation is not the end of a sentence
        keep <- character(0)
        for (z in s) {
          if (length(keep) && grepl("\\b(no|nos|approx|ca|cf|vs|e\\.g|i\\.e|etc|fig|incl|est|art|dr|mr|mrs|ms|st)\\.$", tolower(keep[length(keep)])) && nchar(keep[length(keep)]) < 200)
            keep[length(keep)] <- paste(keep[length(keep)], z) else keep <- c(keep, z)
        }
        keep
      }
      for (s in parts) {
        s <- trimws(s)
        if (nchar(s) < 20 || !grepl("[0-9]", s)) next
        if (!length(narr_content_numbers(s))) next
        if (!grepl("[A-Za-z\u00c0-\u00ff]{3}", s)) next                               # a line of figures alone says nothing
        out[[length(out) + 1]] <- data.frame(page = p, text = substr(s, 1, max_chars), kind = kinds[u], stringsAsFactors = FALSE)
      }
    }
  }
  if (!length(out)) return(data.frame(id = character(0), page = integer(0), text = character(0), kind = character(0), stringsAsFactors = FALSE))
  d <- do.call(rbind, out)
  d <- d[!duplicated(paste(d$page, d$text)), , drop = FALSE]
  d$id <- paste0("C", seq_len(nrow(d)))
  rownames(d) <- NULL
  d[, c("id", "page", "text", "kind")]
}

# does a candidate print this value? (the same reading of numbers as the
# value-in-quote check of the harmoniser)
narr_holds_value <- function(text, value) value_in_quote(value, text)
