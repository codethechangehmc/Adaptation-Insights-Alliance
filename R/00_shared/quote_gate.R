# Quotes only (25 Nov 2026, Lolita: "here it shows that some things are still paraphrased. I want quote only").
# Every narrative field of the template and every quote of a source column must be printed in the document, word for
# word. This replaces the template readme's "quote or paraphrase closely" and the decisions of 19 Nov 2026 (int-s2-v2.8,
# v2.9) that built result statements as sentences.
# A passage is accepted when its words are printed in this order:
#   quote       on one page;
#   page break  the first part in the lower half of one page, the rest in the upper half of the next (a running
#               header or footer between the two parts), each part at least three words;
#   cells       a table row (a passage that holds a figure): every word printed on one page, in at most one run of
#               words per six words, and at most one run made of a single word that is not a number.
# The page text is read twice: as laid out (pdftools, tables keep their rows) and in reading order (pdftotext -raw,
# prose in two columns keeps its sentences).
# A passage of four words or more may begin or end inside a word (the code cuts a window of text around a place name).
# A passage of three words or fewer must be printed as it is. Anything else is the model's own wording and is not kept.
# Needs page_locator.R (pl_doc, pl_words, pl_locate, pl_cite).

qg_tok <- function(x) {
  w <- strsplit(pl_words(x %||% ""), " ", fixed = TRUE)[[1]]
  w[nzchar(w)]
}

# runs of words of w printed in P; NA when a word is not printed at all; attr "starts" = first word of each run
.qg_runs <- function(w, P) {
  P <- paste0(" ", P, " ")
  n <- length(w)
  has <- function(a, b) grepl(paste0(" ", paste(w[a:b], collapse = " "), " "), P, fixed = TRUE)
  if (!all(vapply(seq_len(n), function(k) has(k, k), logical(1)))) return(c(NA_integer_, NA_integer_))
  # runs taken from the left, and from the right; the split with fewer runs wins, then the one with the longest run
  # (from the left alone, an opening printed in another sentence of the page takes words of the next run)
  left <- integer(0); i <- 1L
  while (i <= n) { j <- i; while (j < n && has(i, j + 1L)) j <- j + 1L; left <- c(left, i); i <- j + 1L }
  right <- integer(0); j <- n
  while (j >= 1L) { i <- j; while (i > 1L && has(i - 1L, j)) i <- i - 1L; right <- c(i, right); j <- i - 1L }
  longest <- function(st) max(diff(c(st, n + 1L)))
  starts <- if (length(right) < length(left) || (length(right) == length(left) && longest(right) > longest(left))) right else left
  len <- diff(c(starts, n + 1L))
  singles <- sum(len == 1L & !grepl("^[0-9]+$", w[starts]))
  structure(c(length(starts), singles), starts = starts)
}

# a passage accepted as runs of printed words, with ' ... ' where the document has other words between two runs
# (words left out by the model, or other cells of a table): the omission is shown, as in any quotation
qg_mark <- function(passage, starts) {
  if (length(starts) < 2) return(passage)
  ch <- strsplit(trimws(passage), "\\s+")[[1]]
  cum <- cumsum(vapply(ch, function(x) length(qg_tok(x)), integer(1)))
  cuts <- unique(vapply(starts[-1], function(t) { k <- which(cum >= t)[1]; if (is.na(k)) NA_integer_ else as.integer(k) }, integer(1)))
  cuts <- sort(cuts[!is.na(cuts) & cuts > 1], decreasing = TRUE)
  for (k in cuts) ch <- append(ch, "...", after = k - 1L)
  gsub("\\s*\\.\\.\\.\\s*\\.\\.\\.", " ...", paste(ch, collapse = " "))
}

# the page text in reading order (pdftotext -raw): prose laid out in two columns keeps its sentences together
qg_raw <- function(dd) {
  key <- tolower(basename(dd))
  if (is.null(.PL$raw)) .PL$raw <- list()
  if (!is.null(.PL$raw[[key]])) return(.PL$raw[[key]])
  out <- character(0); path <- pl_doc_path(dd); exe <- Sys.which("pdftotext")
  if (nzchar(path) && nzchar(exe)) {
    tf <- tempfile(fileext = ".txt")
    st <- tryCatch(system2(exe, c("-raw", "-enc", "UTF-8", shQuote(path), shQuote(tf)), stdout = FALSE, stderr = FALSE), error = function(e) 1L)
    if (identical(as.integer(st), 0L) && file.exists(tf) && file.size(tf) > 0) {
      txt <- rawToChar(readBin(tf, "raw", file.size(tf))); Encoding(txt) <- "UTF-8"
      out <- vapply(strsplit(txt, "\f", fixed = TRUE)[[1]], pl_words, character(1), USE.NAMES = FALSE)
    }
    unlink(tf)
  }
  .PL$raw[[key]] <- out
  out
}

qg_check <- function(docs, passage) {
  w <- qg_tok(passage)
  none <- list(ok = FALSE, how = "not in the document", page = NA_integer_, doc = "")
  if (!length(w)) return(modifyList(none, list(how = "empty")))
  docs <- docs[nzchar(docs)]
  key <- paste(paste(docs, collapse = "|"), paste(w, collapse = " "))
  if (is.null(.PL$qg)) .PL$qg <- list()
  if (!is.null(.PL$qg[[key]])) return(.PL$qg[[key]])
  n_w <- length(w)
  # a passage of four words or more may begin or end inside a word (a window cut around a name or a figure)
  s <- if (n_w >= 4) paste(w, collapse = " ") else paste0(" ", paste(w, collapse = " "), " ")
  res <- none
  if (!length(docs)) res$how <- "no document"
  for (dd in docs) {
    D <- pl_doc(dd)
    if (is.null(D) || !length(D$words)) { res$how <- "no document"; next }
    for (P in list(D$words, qg_raw(dd))) {
      hit <- which(grepl(s, paste0(" ", P, " "), fixed = TRUE))
      if (length(hit)) { res <- list(ok = TRUE, how = "quote", page = hit[1], doc = dd); break }
    }
    if (res$ok) break
    if (n_w < 4) next
    # page break: the passage ends one page (lower half) and goes on at the top of the next (upper half)
    for (P in list(D$words, qg_raw(dd))) {
      n <- length(P)
      for (p in which(grepl(paste(w[1:2], collapse = " "), P, fixed = TRUE))) {
        if (p >= n) next
        k <- 2L
        while (k < n_w && grepl(paste(w[1:(k + 1L)], collapse = " "), P[p], fixed = TRUE)) k <- k + 1L
        if (k >= n_w || k < 3L || n_w - k < 3L) next   # each part at least three words: shorter parts match by chance
        a <- paste(w[1:k], collapse = " "); b <- paste(w[(k + 1L):n_w], collapse = " ")
        pa <- regexpr(a, P[p], fixed = TRUE); pb <- regexpr(b, P[p + 1L], fixed = TRUE)
        if (pa > 0 && pb > 0 && pa > 0.5 * nchar(P[p]) && pb < 0.5 * nchar(P[p + 1L])) {
          res <- list(ok = TRUE, how = "page break", page = p, doc = dd); break
        }
      }
      if (res$ok) break
    }
    if (res$ok) break
    # cells: a table row (it holds a figure), every word on one page, in few runs of words
    if (!any(grepl("^[0-9]+$", w))) next
    n <- length(D$words)
    tok <- unique(w); lim <- max(2L, as.integer(ceiling(n_w / 6)))
    for (p in seq_len(n)) {
      if (!all(tok %in% D$tokset[[p]])) next
      r <- .qg_runs(w, D$words[p])
      if (!is.na(r[1]) && r[1] <= lim && r[2] <= 1L) {
        res <- list(ok = TRUE, how = "cells", page = p, doc = dd, marked = qg_mark(passage, attr(r, "starts"))); break }
    }
    if (res$ok) break
  }
  .PL$qg[[key]] <- res
  res
}

# the passages of a field: split at '...' or '…', quotation marks around each removed
qg_split <- function(x) {
  p <- trimws(strsplit(x %||% "", "\\s*(\\.\\.\\.|…)\\s*")[[1]])
  p <- trimws(gsub("^[\"“”']+|[\"“”']+$", "", p))
  p[nzchar(gsub("[^A-Za-z0-9]", "", p))]
}

QG_EMPTY <- c("", "not reported", "none stated", "unclear", "not applicable")

# a passage that is not printed as a whole but lists items (separated by ';' or ' // ', as the model joins list items
# from different places of a page): each item is checked on its own, the printed ones are kept, joined by ' ... '
qg_check_items <- function(docs, p) {
  ck <- qg_check(docs, p)
  if (ck$ok) return(modifyList(ck, list(text = ck$marked %||% p, partial = FALSE)))
  items <- trimws(strsplit(p, "\\s*;\\s+|\\s+//\\s+", perl = TRUE)[[1]])
  items <- items[nzchar(gsub("[^A-Za-z0-9]", "", items))]
  if (length(items) < 2) return(modifyList(ck, list(text = p, partial = FALSE)))
  ci <- lapply(items, function(it) qg_check(docs, it))
  okk <- vapply(ci, `[[`, logical(1), "ok")
  if (!any(okk)) return(modifyList(ck, list(text = p, partial = FALSE)))
  f <- ci[[which(okk)[1]]]
  list(ok = TRUE, how = "items", page = f$page, doc = f$doc, partial = !all(okk),
       text = paste(vapply(which(okk), function(k) ci[[k]]$marked %||% items[k], character(1)), collapse = " ... "))
}

# keep the passages of a field that are printed; text = the field unchanged when every passage is printed
qg_keep <- function(docs, x) {
  x <- x %||% ""
  if (tolower(trimws(x)) %in% QG_EMPTY) return(list(text = x, kept = character(0), dropped = 0L, all_ok = TRUE, pages = integer(0)))
  ps <- qg_split(x)
  ck <- lapply(ps, function(p) qg_check_items(docs, p))
  ok <- vapply(ck, `[[`, logical(1), "ok")
  pages <- vapply(ck, function(z) as.integer(z$page), integer(1))
  mk <- vapply(seq_along(ps), function(k) if (ok[k]) ck[[k]]$text else ps[k], character(1))
  same <- all(ok) && all(mk == ps)
  # all_ok: the field stands as it is (every passage printed, no words left out)
  list(text = if (same) x else paste(mk[ok], collapse = " ... "), kept = mk[ok],
       dropped = sum(!ok) + sum(vapply(ck, function(z) isTRUE(z$partial), logical(1))), all_ok = same,
       pages = pages[ok], docs = vapply(ck[ok], `[[`, character(1), "doc"))
}

# a source cell: every '"quote" (citation) [flags]' whose quote is not printed is replaced by a marker that keeps the
# citation; text outside quotation marks (names as stated, register matches) is left as it is
QG_RX <- "\"([^\"]{2,}?)\"\\s*\\(((?:printed p\\. [0-9]+, )?(?:PDF\\s*)?p\\.?\\s*[0-9][0-9;, -]*)\\)((?:\\s*\\[[^]]*\\])*)"
qg_source <- function(s, docs) {
  s <- s %||% ""
  if (!nzchar(s) || !grepl("\"", s, fixed = TRUE)) return(list(text = s, removed = 0L))
  m <- gregexpr(QG_RX, s, perl = TRUE)[[1]]
  if (m[1] < 0) return(list(text = s, removed = 0L))
  st <- attr(m, "capture.start"); ln <- attr(m, "capture.length")
  out <- character(0); last <- 1L; removed <- 0L
  for (j in seq_along(m)) {
    q <- substr(s, st[j, 1], st[j, 1] + ln[j, 1] - 1L)
    cite <- substr(s, st[j, 2], st[j, 2] + ln[j, 2] - 1L)
    ps <- qg_split(q)
    cks <- lapply(ps, function(p) qg_check_items(docs, p))
    good <- length(ps) > 0 && all(vapply(cks, `[[`, logical(1), "ok"))
    end <- m[j] + attr(m, "match.length")[j] - 1L
    out <- c(out, substr(s, last, m[j] - 1L))
    flags <- substr(s, st[j, 3], st[j, 3] + ln[j, 3] - 1L)
    mk <- if (good) vapply(seq_along(ps), function(k) cks[[k]]$text, character(1)) else ps
    q2 <- if (good && any(mk != ps)) paste(mk, collapse = " ... ") else q
    bad_flag <- grepl("not found on any page|NOT FOUND|NOT VERBATIM", flags)
    if (good && (bad_flag || !identical(q2, q))) {
      # printed after all (the earlier checks read the page text in one order only): the flag goes, the page is the one
      # found; words left out are shown with ' ... '
      ck <- cks[[which.max(nchar(ps))]]
      out <- c(out, "\"", q2, "\" (", if (bad_flag && !is.na(ck$page)) pl_cite(ck$doc, ck$page) else cite, ")",
               gsub("\\s*\\[(not found on any page|NOT FOUND|NOT VERBATIM)\\]", "", flags))
    } else if (good) out <- c(out, substr(s, m[j], end)) else {
      out <- c(out, "[no quote: the text given is not printed in the document; cited ", cite, "]")
      removed <- removed + 1L
    }
    last <- end + 1L
  }
  out <- c(out, substr(s, last, nchar(s)))
  list(text = paste(out, collapse = ""), removed = removed)
}

# a source cell built from passages already checked: '"p1" (PDF p. 3) ... "p2" (printed p. 7, PDF p. 9)'
qg_cite_passages <- function(kept, docs, pages) {
  if (!length(kept)) return("")
  keep <- !duplicated(tolower(kept))
  paste(vapply(which(keep), function(k) paste0("\"", kept[k], "\" (",
    if (!is.na(pages[k]) && nzchar(docs[k])) pl_cite(docs[k], pages[k]) else "page not found", ")"), character(1)), collapse = " ... ")
}
