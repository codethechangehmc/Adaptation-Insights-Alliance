##############################################################################
# narrative_blocks.R - a figure is read with everything attached to it
# (18 Nov 2026, nar-v2.0). Needs narrative_candidates.R and clean_fields.R.
#
# The first candidate finder cut the text at every bullet and every sentence.
# "Construction of 95 seguias; o PACCZO: 60 seguias; o Leverage effect: 35"
# reached the model as three separate lines, and it returned three results:
# the 95 includes the works of partners, the project built 60. A person reads
# the line with its sub-lines. So the unit is now the BLOCK: a paragraph, or a
# bullet with its sub-bullets, or the consecutive lines of a small table (so
# that a total and its rows stay together).
##############################################################################

narr_blocks <- function(pages, sel = rep(TRUE, length(pages)), max_chars = 1100) {
  rep_lines <- .narr_repeated_lines(pages)
  key <- function(l) gsub("[0-9]+", "#", tolower(trimws(l)))
  main_bullet <- "^([•●▪‣⁃➢*]\\s+|[0-9]{1,3}[.)]\\s+|\\(?[a-z ivx]{1,4}\\)\\s+)"
  sub_bullet  <- "^(o|-|–|−)\\s+"
  out <- list()
  for (p in which(sel)) {
    if (narr_skip_page(pages[p])) next
    ln <- strsplit(pages[p], "\n", fixed = TRUE)[[1]]
    ln <- ln[!key(ln) %in% rep_lines]
    units <- character(0); kinds <- character(0); cur <- ""; curkind <- "text"; nrow_cur <- 0
    flush <- function() { if (nzchar(trimws(cur))) { units <<- c(units, cur); kinds <<- c(kinds, curkind) }; cur <<- ""; curkind <<- "text"; nrow_cur <<- 0 }
    for (l in ln) {
      t <- trimws(l)
      if (!nzchar(t)) { if (curkind != "table") flush(); next }
      if (.narr_is_row(l)) {                                   # lines of a table stay together
        if (curkind != "table" || nrow_cur >= 14 || nchar(cur) > max_chars - 150) { flush(); curkind <- "table" }
        cur <- if (nzchar(cur)) paste(cur, t, sep = " // ") else t; nrow_cur <- nrow_cur + 1; next
      }
      if (curkind == "table") flush()
      if (grepl(sub_bullet, t) && nzchar(trimws(cur))) { cur <- paste0(cur, " ; ", t); next }       # a sub-line belongs to the line above
      if (grepl(main_bullet, t)) flush()
      cur <- paste(cur, t)
    }
    flush()
    for (u in seq_along(units)) {
      txt <- gsub("\\s+", " ", trimws(units[u]))
      pieces <- txt
      if (nchar(txt) > max_chars) {                            # a long paragraph is cut at sentence ends
        s <- strsplit(txt, "(?<=[.;?!])\\s+(?=[A-ZÀ-Ü(•])", perl = TRUE)[[1]]
        pieces <- character(0); acc <- ""
        for (z in s) { if (nchar(acc) + nchar(z) > max_chars && nzchar(acc)) { pieces <- c(pieces, acc); acc <- z } else acc <- trimws(paste(acc, z)) }
        if (nzchar(acc)) pieces <- c(pieces, acc)
      }
      for (s in pieces) {
        s <- substr(trimws(s), 1, max_chars + 300)
        if (nchar(s) < 20 || !grepl("[0-9]", s)) next
        if (!length(narr_content_numbers(s))) next
        if (!grepl("[A-Za-zÀ-ÿ]{3}", s)) next
        out[[length(out) + 1]] <- data.frame(page = p, text = s, kind = kinds[u], stringsAsFactors = FALSE)
      }
    }
  }
  if (!length(out)) return(data.frame(id = character(0), page = integer(0), text = character(0), kind = character(0), stringsAsFactors = FALSE))
  d <- do.call(rbind, out)
  d <- d[!duplicated(paste(d$page, d$text)), , drop = FALSE]
  d$id <- paste0("B", seq_len(nrow(d))); rownames(d) <- NULL
  d[, c("id", "page", "text", "kind")]
}

# Arithmetic (18 Nov 2026): figures that add up to another figure of the same
# unit, printed on the same page or the next, are its parts. In the gold
# standard the parts of a result add up to it in 30 of the 36 cases where a
# result has two or more parts in its unit. values, unit, page: vectors of the
# candidate rows; returns for each row the index of its total, or NA.
arith_parts <- function(values, unit, page, can_be_total = rep(TRUE, length(values)), can_be_part = rep(TRUE, length(values)), min_total = 20) {
  v <- suppressWarnings(as.numeric(values)); pg <- suppressWarnings(as.integer(page))
  parent <- rep(NA_integer_, length(v))
  for (ti in order(-v, na.last = NA)) {
    if (!can_be_total[ti] || is.na(v[ti]) || v[ti] < min_total || unit[ti] == "%" || !is.na(parent[ti])) next
    s <- which(can_be_part & is.na(parent) & !is.na(v) & v > 0 & v < v[ti] & unit == unit[ti] & !is.na(pg) & !is.na(pg[ti]) & abs(pg - pg[ti]) <= 1 & seq_along(v) != ti)
    if (length(s) < 2) next
    s <- s[order(abs(pg[s] - pg[ti]), -v[s])]; s <- head(s, 12)
    hits <- list()
    for (n in 2:min(6, length(s))) {
      cb <- utils::combn(s, n)
      ok <- which(abs(colSums(matrix(v[cb], nrow = n)) - v[ti]) <= max(0.5, 0.001 * v[ti]))
      for (o in ok) hits[[length(hits) + 1]] <- cb[, o]
      if (length(hits) > 1) break
    }
    if (length(hits) == 1) parent[hits[[1]]] <- ti                 # one way only to reach the total: no guessing between two
  }
  parent
}
