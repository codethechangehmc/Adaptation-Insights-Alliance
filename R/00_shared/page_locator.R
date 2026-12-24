# Pages of the evidence (24 Nov 2026, Lolita: "all pages in sources are wrong").
# Measured on run 18 (12 projects, 3,833 quotes): 61% of the quotes were on the page they cited. The model cites the page
# after the one that prints the quote (Malawi 78, Eritrea 38, Gambia 33), the page before, or the number printed on the
# page instead of the PDF page (Djibouti, Morocco, Namibia: printed = PDF - 1 or - 2). The template readme asks for
# printed page numbers ("use printed page numbers, or PDF page numbers marked 'PDF p.' where pages are unnumbered").
# Here, every quote of a source cell is looked for in the document, page by page, and its citation is set to the page
# that prints it: "printed p. 54, PDF p. 59" when the page prints its number, "PDF p. 59" otherwise. A quote that is
# printed on no page keeps its citation and is marked [not found on any page]. The template page fields are rebuilt
# from the corrected citations.

`%||%` <- function(x, y) if (is.null(x)) y else x
.PL <- new.env()

pl_doc_path <- function(doc) {
  doc <- basename(doc %||% "")
  if (!nzchar(doc)) return("")
  if (is.null(.PL$ledger)) .PL$ledger <- tryCatch(read.csv(file.path(GL_ROOT, "04_Screening", "scope_screen.csv"), stringsAsFactors = FALSE,
                                                             fileEncoding = "UTF-8-BOM"), error = function(e) data.frame(filename = character(0), folder = character(0)))
  k <- which(tolower(.PL$ledger$filename) == tolower(doc))
  p <- if (length(k)) file.path(DOCS_ROOT, .PL$ledger$folder[k[1]], .PL$ledger$filename[k[1]]) else ""
  if (nzchar(p) && file.exists(p)) return(p)
  hit <- list.files(DOCS_ROOT, pattern = paste0("^", gsub("([.()\\[\\]{}^$+*?|])", "\\\\\\1", doc), "$"), recursive = TRUE, full.names = TRUE, ignore.case = TRUE)
  if (length(hit)) hit[1] else ""
}

pl_words <- function(x) {
  x <- tolower(iconv(x %||% "", "UTF-8", "ASCII//TRANSLIT", sub = " "))
  x <- gsub("([a-z])-\\s*\n\\s*([a-z])", "\\1\\2", x)
  w <- regmatches(x, gregexpr("[a-z]+|[0-9]+", x))[[1]]
  paste(w, collapse = " ")
}

# the number printed on each page (header or footer), kept only when a neighbouring page continues the sequence
pl_printed <- function(pages) {
  n <- length(pages); lab <- rep(NA_integer_, n)
  for (i in seq_len(n)) {
    ls <- trimws(strsplit(pages[i], "\n", fixed = TRUE)[[1]]); ls <- ls[nzchar(ls)]
    if (!length(ls)) next
    for (l in unique(c(head(ls, 3), tail(ls, 3)))) {
      m <- regmatches(l, regexec("^(?:[Pp]age\\s+)?(\\d{1,3})(?:\\s+of\\s+\\d{1,3})?$", l, perl = TRUE))[[1]]
      if (!length(m)) m <- regmatches(l, regexec("[Pp]age\\s+(\\d{1,3})(?:\\s+of\\s+\\d{1,3})?\\s*$", l, perl = TRUE))[[1]]
      if (!length(m)) m <- regmatches(l, regexec("[\"”]\\s+(\\d{1,3})\\s*$", l, perl = TRUE))[[1]]
      if (length(m)) { lab[i] <- as.integer(m[2]); break }
    }
  }
  ok <- vapply(seq_len(n), function(i) !is.na(lab[i]) &&
                 ((i > 1 && !is.na(lab[i - 1]) && lab[i - 1] == lab[i] - 1L) || (i < n && !is.na(lab[i + 1]) && lab[i + 1] == lab[i] + 1L)), logical(1))
  lab[!ok] <- NA_integer_
  lab
}

pl_doc <- function(doc) {
  key <- tolower(basename(doc %||% ""))
  if (!nzchar(key)) return(NULL)
  if (!is.null(.PL[[key]])) return(.PL[[key]])
  path <- pl_doc_path(doc)
  pages <- if (nzchar(path)) tryCatch(suppressMessages(pdftools::pdf_text(path)), error = function(e) character(0)) else character(0)
  wd <- vapply(pages, pl_words, character(1), USE.NAMES = FALSE)
  x <- list(words = wd, tokset = lapply(strsplit(wd, " ", fixed = TRUE), unique), printed = pl_printed(pages))
  assign(key, x, envir = .PL)
  x
}

# the page that prints a quote: the cited page when it prints it, else the page holding most of the quote's 6-word
# sequences (at least half of them), the nearest to the cited page; NA when no page prints it
pl_locate <- function(doc, quote, cited = NA_integer_) {
  D <- pl_doc(doc)
  if (is.null(D) || !length(D$words)) return(NA_integer_)
  parts <- strsplit(quote, "\\s*(\\.\\.\\.|…)\\s*")[[1]]
  w <- strsplit(pl_words(parts[which.max(nchar(parts))]), " ", fixed = TRUE)[[1]]
  w <- w[nzchar(w)]
  if (length(w) < 4) return(NA_integer_)
  ck <- paste(tolower(basename(doc)), paste(w, collapse = " "), cited)
  if (!is.null(.PL$memo[[ck]])) return(.PL$memo[[ck]])
  k <- min(6L, length(w))
  sh <- unique(vapply(seq_len(length(w) - k + 1L), function(i) paste(w[i:(i + k - 1L)], collapse = " "), character(1)))
  if (length(sh) > 40) sh <- sh[unique(round(seq(1, length(sh), length.out = 40)))]
  sc <- Reduce(`+`, lapply(sh, function(s) as.integer(grepl(s, D$words, fixed = TRUE))))
  best <- max(sc)
  cand <- if (best >= max(1, 0.5 * length(sh))) which(sc >= best) else integer(0)
  if (!length(cand)) {
    # a table row or a passage laid out in columns does not keep its words in order: the page must hold every number
    # of the quote and at least 80% of its words
    tok <- unique(w); nums <- tok[grepl("^[0-9]+$", tok)]; wq <- setdiff(tok, nums)
    if (length(nums) >= 1 || length(wq) >= 6) {
      cov <- vapply(D$tokset, function(ts) if (length(nums) && !all(nums %in% ts)) 0 else if (length(wq)) mean(wq %in% ts) else 1, numeric(1))
      if (max(cov) >= 0.8) cand <- which(cov >= max(cov) - 1e-9)
    }
  }
  res <- if (!length(cand)) NA_integer_ else if (!is.na(cited) && cited %in% cand) as.integer(cited) else
    if (!is.na(cited)) cand[which.min(abs(cand - cited))] else cand[1]
  if (is.null(.PL$memo)) .PL$memo <- list()
  .PL$memo[[ck]] <- res
  res
}

pl_cite <- function(doc, p) {
  D <- pl_doc(doc)
  lab <- if (!is.null(D) && p >= 1 && p <= length(D$printed)) D$printed[p] else NA_integer_
  if (is.na(lab) || lab == p) paste0("PDF p. ", p) else paste0("printed p. ", lab, ", PDF p. ", p)
}

# rewrite every '"quote" (PDF p. N)' or '"quote" (p. N)' of a source cell; returns the cell and the pages found
PL_RX <- "\"([^\"]{12,}?)\"\\s*\\((?:PDF\\s*)?p\\.?\\s*([0-9][0-9;, -]*)\\)"
pl_fix_source <- function(s, docs) {
  s <- s %||% ""
  if (!nzchar(s) || !grepl("\"", s, fixed = TRUE)) return(list(text = s, pages = integer(0), docs = character(0)))
  m <- gregexpr(PL_RX, s, perl = TRUE)[[1]]
  if (m[1] < 0) return(list(text = s, pages = integer(0), docs = character(0)))
  st <- attr(m, "capture.start"); ln <- attr(m, "capture.length")
  out <- character(0); last <- 1L; pages <- integer(0); pdocs <- character(0)
  for (j in seq_along(m)) {
    q <- substr(s, st[j, 1], st[j, 1] + ln[j, 1] - 1L)
    cited <- suppressWarnings(as.integer(regmatches(substr(s, st[j, 2], st[j, 2] + ln[j, 2] - 1L), regexpr("[0-9]+", substr(s, st[j, 2], st[j, 2] + ln[j, 2] - 1L)))))
    if (!length(cited)) cited <- NA_integer_
    found <- NA_integer_; fdoc <- ""
    for (dd in docs) { found <- pl_locate(dd, q, cited); if (!is.na(found)) { fdoc <- dd; break } }
    cite_start <- st[j, 2] - 1L
    open <- regexpr("\\((?:PDF\\s*)?p", substr(s, m[j], m[j] + attr(m, "match.length")[j] - 1L), perl = TRUE)
    head <- substr(s, last, m[j] + open - 2L)
    tail_end <- m[j] + attr(m, "match.length")[j] - 1L
    if (is.na(found)) {
      out <- c(out, head, substr(s, m[j] + open - 1L, tail_end), " [not found on any page]")
      if (!is.na(cited)) { pages <- c(pages, cited); pdocs <- c(pdocs, docs[1]) }
    } else {
      out <- c(out, head, "(", pl_cite(fdoc, found), ")")
      pages <- c(pages, found); pdocs <- c(pdocs, fdoc)
    }
    last <- tail_end + 1L
  }
  out <- c(out, substr(s, last, nchar(s)))
  list(text = paste(out, collapse = ""), pages = pages, docs = pdocs)
}

# a template page field ("p. 54 (PDF p. 59); PDF p. 12") from the pages of the corrected sources
pl_page_field <- function(pages, docs) {
  if (!length(pages)) return("")
  key <- unique(paste(docs, pages))
  vals <- vapply(key, function(k) { d <- sub(" [0-9]+$", "", k); p <- as.integer(sub("^.* ", "", k))
    D <- pl_doc(d); lab <- if (!is.null(D) && p <= length(D$printed)) D$printed[p] else NA
    if (is.na(lab) || lab == p) paste0("PDF p. ", p) else paste0("p. ", lab, " (PDF p. ", p, ")") }, character(1))
  paste(vals[order(as.integer(sub("^.* ", "", key)))], collapse = "; ")
}

# all source columns of a data frame, and the page fields rebuilt from them; docs_of(i) gives the documents of row i
pl_fix_frame <- function(df, src_cols, page_fields, docs_of) {
  n_moved <- 0L; n_nf <- 0L; n_all <- 0L
  got <- setNames(vector("list", length(src_cols)), src_cols)
  for (cc in intersect(src_cols, names(df))) {
    got[[cc]] <- vector("list", nrow(df))
    for (i in seq_len(nrow(df))) {
      before <- df[[cc]][i]
      r <- pl_fix_source(before, docs_of(i))
      got[[cc]][[i]] <- r
      if (!identical(r$text, before)) df[[cc]][i] <- r$text
      n_all <- n_all + length(r$pages)
      n_nf <- n_nf + lengths(regmatches(r$text, gregexpr("[not found on any page]", r$text, fixed = TRUE)))
    }
  }
  for (pf in names(page_fields)) {
    if (!pf %in% names(df)) next
    for (i in seq_len(nrow(df))) {
      pg <- integer(0); dc <- character(0)
      for (cc in page_fields[[pf]]) if (!is.null(got[[cc]])) { pg <- c(pg, got[[cc]][[i]]$pages); dc <- c(dc, got[[cc]][[i]]$docs) }
      if (length(pg)) df[[pf]][i] <- pl_page_field(pg, dc)
    }
  }
  cat("  evidence pages: ", n_all, " citation(s) checked against the page that prints the quote; ", n_nf, " quote(s) printed on no page\n", sep = "")
  df
}
