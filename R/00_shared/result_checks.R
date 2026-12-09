##############################################################################
# result_checks.R - checks of a result row against its own quote (20 Nov 2026,
# after the review of test run 14b against the documents).
#
# A check here tests the ROLE of a figure in the document, not only that the
# number is printed somewhere on the page:
#   rc_bt_check()      a baseline or a target is kept only when the document
#                      prints that number in that role (a role word next to it,
#                      or a table whose page names the column); otherwise the
#                      number next to the role word in the same quote is taken,
#                      or the field is left empty. Template readme: "enter if
#                      reported; leave blank otherwise".
#   rc_not_achieved()  a figure that is not an achievement: future or intention
#                      in the clause that carries it, a capacity or design
#                      figure, the situation before the project, the scope of a
#                      plan or study.
#   rc_other_funder()  a quote that credits the figure to another funder or
#                      programme ("with support of ... from NORAD funding"):
#                      flagged for the reviewer, never removed by code.
#   rc_indirect()      "indirectly" in the clause of the figure: indirect
#                      beneficiaries.
#   rc_sex_group()     the sex group a part names (women, men), for a part that
#                      takes the metric of its total.
# All functions are plain: text in, decision out, no model call.
##############################################################################

.rc_norm <- function(x) {
  t <- gsub("\\s+", " ", trimws(iconv(as.character(x %||% ""), to = "ASCII//TRANSLIT", sub = " ")))
  gsub("(?<=\\d),(?=\\d{1,2}(?![\\d,]))", ".", t, perl = TRUE)          # a decimal comma: "3,9" is 3.9 (French reports)
}
`%||%` <- function(a, b) if (is.null(a)) b else a

# numbers printed in a text, with their positions; "1 million", "5.26 million" multiplied
rc_numbers <- function(txt, table = FALSE) {
  t <- .rc_norm(txt)
  sep <- if (table) "," else "[ ,]"
  rx <- paste0("(?<![\\w.])(\\d{1,3}(?:", sep, "\\d{3}(?![\\d%]))+(?:\\.\\d+)?|\\d+(?:\\.\\d+)?)(\\s*(million|billion|mn\\b))?")   # not "m": 19 m is metres
  m <- gregexpr(rx, t, perl = TRUE, ignore.case = TRUE)[[1]]
  out <- data.frame(num = numeric(0), start = integer(0), end = integer(0))
  if (m[1] > 0) {
    s <- regmatches(t, list(m))[[1]]
    base <- suppressWarnings(as.numeric(gsub("[ ,]", "", sub("(?i)\\s*(million|billion|mn)$", "", s, perl = TRUE))))
    mult <- ifelse(grepl("billion", s, ignore.case = TRUE), 1e9, ifelse(grepl("million|mn$", s, ignore.case = TRUE), 1e6, 1))
    out <- data.frame(num = base * mult, start = as.integer(m), end = as.integer(m) + attr(m, "match.length") - 1L)
  }
  # numbers written as words ("the top ten", "Five targeted institutions")
  W <- c(one = 1, two = 2, three = 3, four = 4, five = 5, six = 6, seven = 7, eight = 8, nine = 9, ten = 10, eleven = 11, twelve = 12,
         thirteen = 13, fourteen = 14, fifteen = 15, sixteen = 16, seventeen = 17, eighteen = 18, nineteen = 19, twenty = 20,
         thirty = 30, forty = 40, fifty = 50, sixty = 60, seventy = 70, eighty = 80, ninety = 90, hundred = 100)
  w <- gregexpr(paste0("\\b(", paste(names(W), collapse = "|"), ")\\b"), tolower(t), perl = TRUE)[[1]]
  if (w[1] > 0) {
    ww <- regmatches(tolower(t), list(w))[[1]]
    out <- rbind(out, data.frame(num = unname(W[ww]), start = as.integer(w), end = as.integer(w) + attr(w, "match.length") - 1L))
    out <- out[order(out$start), , drop = FALSE]
  }
  out
}
.rc_same <- function(a, b) !is.na(a) & !is.na(b) & abs(a - b) <= 1e-9 * pmax(1, abs(a), abs(b))
.rc_num <- function(x) suppressWarnings(as.numeric(gsub("[ ,]", "", as.character(x %||% ""))))
rc_is_table_row <- function(q) {
  t <- .rc_norm(q)
  if (grepl(" // ", q, fixed = TRUE) || grepl("\\d[\\d.,]*%?\\s+\\d[\\d.,]*%?(\\s|$)", t, perl = TRUE)) return(TRUE)
  # three figures or more with at most two short words between them ("19 m 14 m 11m 17 m", "95 ha 275 ha 200 ha")
  w <- strsplit(t, " ")[[1]]; k <- which(grepl("^-?\\d", w))
  # 20 Nov 2026 (run 18): the indicator number that opens a row ("9 Area dominated - 95 ha 275 ha 200 ha") is not a cell
  if (length(k) && k[1] == 1 && grepl("^\\d{1,2}'?$", w[1])) k <- k[-1]
  length(k) >= 3 && all(diff(k) <= 3)
}
# a number written with a space between thousands in a table row ("2 540 Households", "20 047"): present as a pair
.rc_pairs <- function(t) {
  m <- gregexpr("(?<![\\d.,])[1-9]\\d? \\d{3}(?![\\d%.,])", t, perl = TRUE)[[1]]
  if (m[1] < 0) return(numeric(0))
  as.numeric(gsub(" ", "", regmatches(t, list(m))[[1]]))
}

RC_TARGET_CUE <- "\\b(targets?|targeted|goals?|planned|expected|envisaged|objectives?|end[- ]of[- ]project|eop|ceo endorsement|at pif|cible|prevu|objectifs?)\\b"
RC_BASE_CUE   <- "\\b(baselines?|base line|reference (value|year|situation)|initially|initial value|at the start|starting at|before the (project|intervention)|situation de reference|valeur de reference|valeur initiale|situation initiale|indicator situation|situation of reference|reference situation|initial situation|basic situation|situation de base)\\b"

# the role word nearest to a number occurrence, within `win` characters on either side
.rc_role <- function(t, start, end, win = 40) {
  lo <- max(1, start - win); hi <- min(nchar(t), end + win)
  seg <- tolower(substr(t, lo, hi)); pos <- start - lo + 1
  best <- ""; bd <- Inf
  for (k in c("target", "base")) {
    rx <- if (k == "target") RC_TARGET_CUE else RC_BASE_CUE
    m <- gregexpr(rx, seg, perl = TRUE)[[1]]
    if (m[1] < 0) next
    d <- pmin(abs(m - pos), abs(m + attr(m, "match.length") - (pos + end - start + 1)))
    if (min(d) < bd) { bd <- min(d); best <- k }
  }
  best
}
# "from 1.6 MT/ha to a peak of 2.4": the number before "to <value>" is a baseline
.rc_from_to <- function(t, nums, i, value) {
  before <- tolower(substr(t, max(1, nums$start[i] - 30), nums$start[i] - 1))
  if (!grepl("\\b(from|starting at|up from)\\b[^.;]{0,25}$", before, perl = TRUE)) return(FALSE)
  after <- tolower(substr(t, nums$end[i] + 1, min(nchar(t), nums$end[i] + 45)))
  m <- regexpr("\\b(to|reaching|reached|rising to)\\b", after, perl = TRUE)
  if (m < 0 || grepl("[.;]", substr(after, 1, m))) return(FALSE)
  nxt <- which(nums$start > nums$end[i] + m)[1]
  !is.na(nxt) && .rc_same(nums$num[nxt], value)
}
.rc_year_like <- function(x, raw) !is.na(x) & x >= 1990 & x <= 2035 & x == round(x) & !grepl(",", raw)

# baseline and target of one row. page_low: the lower-case text of the row's page ("" when unknown)
# table lines of the document as evidence. `lines` is a data frame: text, base_ok, target_ok (the line's page or the
# page before it carries a baseline / target column heading). A line counts when it prints the result value and the
# number x (twice when x equals the value) and shares a word of five letters or more with the result's label.
RC_STOP <- c("number", "total", "project", "projects", "value", "values", "percentage", "people", "which", "their", "under", "other", "about", "these", "those", "level")
.rc_words <- function(s) { w <- unique(strsplit(tolower(gsub("[^A-Za-z]+", " ", .rc_norm(s))), " ")[[1]]); w[nchar(w) >= 5 & !w %in% RC_STOP] }
rc_doc_lines <- function(pages) {
  empty <- data.frame(text = character(0), base_ok = logical(0), target_ok = logical(0))
  if (!length(pages)) return(empty)
  low <- tolower(gsub("\\s+", " ", pages))
  bh <- grepl(RC_BASE_CUE, low, perl = TRUE); th <- grepl(RC_TARGET_CUE, low, perl = TRUE)
  L <- do.call(rbind, lapply(seq_along(pages), function(k) {
    ln <- strsplit(pages[k], "\n")[[1]]; ln <- ln[nzchar(trimws(ln))]
    if (!length(ln)) return(NULL)
    near <- function(h) h[k] || (k > 1 && h[k - 1]) || (k < length(h) && h[k + 1])     # headings on the page, the one before or after
    data.frame(text = ln, base_ok = near(bh), target_ok = near(th), stringsAsFactors = FALSE)
  }))
  if (is.null(L)) return(empty)
  # only table lines under a role heading can be evidence; their figures and words are read once
  L <- L[(L$base_ok | L$target_ok) & vapply(L$text, rc_is_table_row, logical(1)), , drop = FALSE]
  L$nums <- lapply(L$text, function(s) { tt <- .rc_norm(s); c(rc_numbers(tt, TRUE)$num, .rc_pairs(tt)) })
  L$words <- lapply(L$text, .rc_words)
  L
}
.rc_line_evidence <- function(lines, value, x, role = "base", label = "") {
  v <- .rc_num(value); xn <- .rc_num(x)
  if (is.null(lines) || !NROW(lines) || is.na(v) || is.na(xn) || !is.data.frame(lines) || is.null(lines$nums)) return(FALSE)
  ok <- if (role == "base") lines$base_ok else lines$target_ok
  lw <- .rc_words(label)
  for (k in which(ok)) {
    allv <- lines$nums[[k]]
    if (!any(.rc_same(allv, v))) next
    if (!(if (.rc_same(xn, v)) sum(.rc_same(allv, xn)) >= 2 else any(.rc_same(allv, xn)))) next
    if (length(lw) && !length(intersect(lw, lines$words[[k]]))) next
    return(TRUE)
  }
  FALSE
}
# 20 Nov 2026 (run 18, Morocco PACCZO): a results table with a mid-term column ("Basic situation | Mid-term value |
# Recent value | Target"). The model took the mid-term figure for the baseline in ten rows. In such a table a
# baseline is not kept when the row prints '-' before it (the baseline cell is empty), or when it is printed in the
# cell just before the value with nothing between them (that cell is the mid-term column).
RC_MIDTERM_HEAD <- "mid[- ]?term (value|situation)|valeur (a|à) mi[- ]parcours|valeur intermédiaire"
.rc_dash <- "(^|\\s)[-–—](\\s|$)"
.rc_midterm_baseline <- function(t, nums, value, x, target = "") {
  v <- .rc_num(value); xn <- .rc_num(x); tn <- .rc_num(target)
  iv <- which(.rc_same(nums$num, v)); ib <- which(.rc_same(nums$num, xn))
  if (!length(iv) || !length(ib)) return("")
  # the value's own cell: printed twice with another target, the second is the recent value (the first is the
  # mid-term value); when the target equals the value, the first is the recent value and the second the target
  pv <- if (length(iv) >= 2 && !(!is.na(tn) && .rc_same(tn, v))) iv[length(iv)] else iv[1]
  pb <- ib[ib < pv]
  if (!length(pb)) return("")
  pb <- pb[1]
  if (grepl(.rc_dash, substr(t, 1, nums$start[pb] - 1), perl = TRUE)) return("the baseline cell of the row is '-', so this figure is the mid-term value")
  if (pv - pb == 1 && !grepl(.rc_dash, substr(t, nums$end[pb] + 1, nums$start[pv] - 1), perl = TRUE))
    return("it is printed in the cell just before the value, the mid-term column of the table")
  ""
}
rc_bt_check <- function(value, baseline, target, quote, page_low = "", lines = NULL, label = "") {
  out <- list(baseline = baseline %||% "", target = target %||% "", note = "")
  if (!nzchar(out$baseline) && !nzchar(out$target)) return(out)
  t <- .rc_norm(quote); v <- .rc_num(value)
  table <- rc_is_table_row(quote)
  # 20 Nov 2026 (run 16, Zambia): a quote that prints its own column headings, as the GEF core indicator tables
  # do ("Ha (Expected at PIF) ... Ha (Achieved at TE)"), decides the roles; the page's headings count only when
  # the quote has none. "Expected at PIF" is a target, never a baseline.
  qhead <- table && grepl("\\b(expected at|achieved at)\\b", tolower(t), perl = TRUE)
  nums <- rc_numbers(t, table)
  if (!nzchar(t) || !nrow(nums)) {
    kb <- nzchar(out$baseline) && .rc_line_evidence(lines, value, out$baseline, "base", label)
    kt <- nzchar(out$target) && .rc_line_evidence(lines, value, out$target, "target", label)
    if (!kb && nzchar(out$baseline)) { out$note <- paste0("baseline ", out$baseline, " not kept: no quote or table line prints it"); out$baseline <- "" }
    if (!kt && nzchar(out$target)) { out$note <- paste(c(out$note[nzchar(out$note)], paste0("target ", out$target, " not kept: no quote or table line prints it")), collapse = "; "); out$target <- "" }
    return(out)
  }
  is_val <- .rc_same(nums$num, v)
  role <- vapply(seq_len(nrow(nums)), function(i) {
    if (!table && .rc_from_to(t, nums, i, v)) return("base")
    .rc_role(t, nums$start[i], nums$end[i])
  }, character(1))
  raw <- substring(t, nums$start, nums$end)
  notes <- character(0)
  # 20 Nov 2026 (run 18): a baseline equal to the target and printed only once is one cell read twice (Eritrea
  # output table "most recent value | end target": 25 dams with baseline 15 and target 15; Gambia "Actual | Planned").
  # The target stays; the baseline is left empty.
  if (nzchar(out$baseline) && nzchar(out$target) && .rc_same(.rc_num(out$baseline), .rc_num(out$target))) {
    xb <- .rc_num(out$baseline)
    cnt <- sum(.rc_same(nums$num, xb)) + sum(.rc_same(.rc_pairs(t), xb)) - (if (!is.na(v) && .rc_same(v, xb)) 1 else 0)
    if (cnt <= 1) { notes <- c(notes, paste0("baseline ", out$baseline, " not kept: the same figure as the target, printed once")); out$baseline <- "" }
  }
  mt <- table && nzchar(page_low) && grepl(RC_MIDTERM_HEAD, page_low, perl = TRUE)
  for (f in c("baseline", "target")) {
    x <- out[[f]]; if (!nzchar(x)) next
    if (f == "baseline" && mt) {
      why <- .rc_midterm_baseline(t, nums, value, x, out$target)
      if (nzchar(why)) { out$baseline <- ""; notes <- c(notes, paste0("baseline ", x, " not kept: ", why)); next }
    }
    xn <- .rc_num(x); want <- if (f == "baseline") "base" else "target"
    occ <- which(.rc_same(nums$num, xn))
    if (table && !length(occ) && any(.rc_same(.rc_pairs(t), xn))) occ <- -1L     # printed as a spaced pair ("2 540")
    if (!is.na(xn) && !is.na(v) && .rc_same(xn, v)) {            # equal to the result: must be printed a second time
      if (table) ok <- length(occ) >= 2 || (f == "target" && grepl("target (attained|met|achieved|reached)|100 ?%", tolower(t)))
      else ok <- any(role[occ] == want) && length(occ) >= 2
    } else if (table) {
      cue <- if (f == "baseline") RC_BASE_CUE else RC_TARGET_CUE
      ok <- length(occ) >= 1 && (if (qhead) grepl(cue, tolower(t), perl = TRUE) else (!nzchar(page_low) || grepl(cue, page_low, perl = TRUE)))
    } else ok <- any(role[occ] == want & !is_val[occ])
    if (ok) next
    # a table line of the result's page (or the page before) that prints the value and this number, under role headings
    if (!qhead && .rc_line_evidence(lines, value, x, if (f == "baseline") "base" else "target", label)) next
    # recover: the one number printed next to the role word in the same quote (sentences only)
    cand <- if (table) integer(0) else which(role == want & !is_val & !.rc_year_like(nums$num, raw))
    vals <- unique(nums$num[cand])
    if (length(vals) == 1) {
      out[[f]] <- format(vals, scientific = FALSE, trim = TRUE, drop0trailing = TRUE)
      notes <- c(notes, paste0(f, " ", x, " replaced by ", out[[f]], ", the number the quote prints as the ", f))
    } else {
      out[[f]] <- ""
      notes <- c(notes, paste0(f, " ", x, " not kept: the document does not print it as the ", f, if (table) " (table column not verifiable)" else ""))
    }
  }
  out$note <- paste(notes, collapse = "; ")
  out
}

# the clause of a quote that carries the value (between sentence or semicolon boundaries)
rc_clause <- function(quote, value) {
  t <- .rc_norm(quote); v <- .rc_num(value)
  nums <- rc_numbers(t, rc_is_table_row(quote)); k <- which(.rc_same(nums$num, v))
  if (!length(k)) return("")
  p <- nums$start[k[1]]
  b <- gregexpr("[.;:!?](\\s|$)|\\s//\\s|\\(\\s*(i|ii|iii|iv|v|vi|vii|viii|ix|x)\\)", t, perl = TRUE)[[1]]
  b <- if (b[1] < 0) integer(0) else as.integer(b)
  lo <- max(c(0, b[b < p])) + 1; hi <- min(c(nchar(t), b[b > p]))
  tolower(substr(t, lo, hi))
}

# the text just before the figure (the words that qualify it)
.rc_pre <- function(quote, value, n = 45) {
  t <- .rc_norm(quote); nums <- rc_numbers(t, rc_is_table_row(quote)); k <- which(.rc_same(nums$num, .rc_num(value)))
  if (!length(k)) return("")
  tolower(substr(t, max(1, nums$start[k[1]] - n), nums$start[k[1]] - 1))
}
rc_not_achieved <- function(value, quote, stated = "") {
  c1 <- rc_clause(quote, value)
  st <- tolower(.rc_norm(stated))
  pre <- .rc_pre(quote, value)
  tab <- rc_is_table_row(quote) ||   # an indicator label and its value: its words are the indicator's, not a promise
    grepl("^\\s*(core indicator|indicator|output [0-9]|outcome [0-9]|number of|no\\.? of|total no\\.?|% of|percentage of|share of|proportion of)", tolower(.rc_norm(quote)), perl = TRUE)
  if (!tab && grepl("\\b(will|shall|is to be|are to be|to be (selected|built|established|developed|completed|financed|implemented)|plans to|planned to|intends? to|is expected to|are expected to)\\b", c1, perl = TRUE) &&
      !grepl("\\bwould (recommend|like)\\b", c1))
    return("not achieved: the clause of the figure is in the future or states an intention")
  if (grepl("\\b(for producing|capacity to produce|production capacity of|designed to (produce|hold|serve|store|irrigate)|able to produce|can produce|could produce)\\b[^.;,]{0,15}$", pre, perl = TRUE))
    return("not achieved: a capacity or design figure")
  if (grepl("\\b(operational before|before (receiving )?the trainings?|prior to the (project|training))\\b", st, perl = TRUE) ||
      grepl("\\b(operational before|before (receiving )?the trainings?|prior to the (project|training))\\b[^.;]{0,40}$", pre, perl = TRUE))
    return("the situation before the project, not a result")
  if (!tab && !grepl("\\bstudy (trips?|tours?|visits?)\\b", pre) &&
      grepl("\\b(plan|plans|strategy|study|studies|assessment|proposals?)\\s+(for|of|covering|covers)\\b[^.;]{0,30}$", pre, perl = TRUE))
    return("the scope of a plan, study or proposal, not a result")
  ""
}

# another funder or programme credited in the clause of the figure or the sentence around it
# money_only (20 Nov 2026, run 16, Lesotho): only a phrase that names another funder's money ("with support of
# $3.192 million from NORAD funding") counts; such a figure is set aside, not only flagged. A decimal point inside
# an amount does not end the phrase (it did, and the NORAD sentence was missed).
RC_MONEY <- "(\\$|\\bus\\$|\\busd\\b|\\beur\\b|\\bmillion\\b|\\bfunding\\b|\\bfunds?\\b|\\bgrants?\\b|\\bfinanc)"
rc_other_funder <- function(quote, value, own_text, context = "", money_only = FALSE) {
  t <- .rc_norm(paste(context, quote))
  m <- regmatches(t, gregexpr("(with (the )?support (of|from)|supported by|funded by|financed by|funding from|from [A-Z][A-Za-z]+ funding|facilitated by)(?:[^.;]|\\.(?=[0-9])){0,80}", t, perl = TRUE))[[1]]
  if (!length(m)) return("")
  own <- tolower(.rc_norm(own_text))
  # the project's own organisations also by their initials (World Food Programme -> WFP)
  caps <- regmatches(own_text, gregexpr("\\b[A-Z][a-z]+(?:\\s+(?:for|of|and|the|de|du|des|la|le)?\\s*[A-Z][a-z]+){1,6}", own_text, perl = TRUE))[[1]]
  if (length(caps)) own <- paste(own, tolower(paste(vapply(caps, function(z) paste(substr(regmatches(z, gregexpr("\\b[A-Z][a-z]+", z))[[1]], 1, 1), collapse = ""), ""), collapse = " ")))
  for (s in m) {
    if (grepl("^(supported|funded|financed) by (the|this) (project|programme|program)", tolower(s))) next
    if (money_only && !grepl(RC_MONEY, tolower(s), perl = TRUE)) next
    s60 <- substr(s, 1, 75)
    acr <- regmatches(s60, gregexpr("\\b[A-Z]{3,}\\b", s60, perl = TRUE))[[1]]
    org <- regmatches(s60, gregexpr("\\b([A-Z][a-z]+ ){0,4}(Fund|Agency|Foundation|Bank|Programme|Program|Facility|Cooperation|Union|Organi[sz]ation)\\b", s60, perl = TRUE))[[1]]
    nm <- setdiff(unique(c(acr, org)), c("USD", "EUR", "US"))
    other <- nm[!vapply(tolower(nm), function(z) grepl(paste0("\\b", z, "\\b"), own), logical(1))]
    if (length(other)) return(if (money_only)
      paste0("achieved with the money of another funder (", paste(unique(other), collapse = ", "), "): \"", substr(s, 1, 90), "\"")
      else paste0("To check: the quote credits ", paste(unique(other), collapse = ", "), " (", substr(s, 1, 90), "); possibly not a result of this project"))
  }
  ""
}

# 20 Nov 2026 (run 16, Rwanda): applications or applicants to a call are a step of selection, not an achievement
rc_process_count <- function(unit_stated, metric_stated = "", quote = "", value = "") {
  u <- tolower(.rc_norm(unit_stated)); m <- tolower(.rc_norm(metric_stated))
  if (!grepl("^\\s*(applications?|applicants?)\\b", u, perl = TRUE) &&
      !grepl("^\\s*((the )?(number|no\\.?) of )?(applications?|applicants?)\\b", m, perl = TRUE)) return("")
  if (grepl("\\b(approved|funded|financed|granted|awarded|successful)\\b", paste(u, m, rc_clause(quote, value)), perl = TRUE)) return("")
  "applications or applicants to a call: a step of selection, not an achievement"
}

# 20 Nov 2026 (run 17, Lesotho: '10 districts' reached by outreach, '4 districts' where anticipatory action was
# triggered, '3 districts' covered by a tool): a count whose unit is only a kind of place says where the project
# worked. It is a result only when the places themselves changed (villages where tenure was clarified).
RC_PLACE_UNIT <- "^(districts?|villages?|sites?|count(y|ies)|provinces?|regions?|communes?|municipalit(y|ies)|woredas?|kebeles?|chiefdoms?|localities|locations?|zones?|countries)$"
rc_place_count <- function(unit_stated, metric_stated = "", stated = "") {
  u <- tolower(trimws(.rc_norm(unit_stated)))
  if (!grepl(RC_PLACE_UNIT, u, perl = TRUE)) return("")
  if (grepl("\\b(adopted|adopting|clarified|certified|declared|electrified|connected|rehabilitated|restored|demarcated|titled|free)\\b", tolower(.rc_norm(paste(metric_stated, stated))), perl = TRUE)) return("")
  "a count of places: it says where the project worked, not what it achieved"
}

# 20 Nov 2026 (run 17, Djibouti: "Status of implementation of the project monitoring and implementation plan 100%"):
# a figure of the project's own management is not a result
RC_MANAGEMENT <- paste0("\\b(implementation|execution)( status| rate)? of the (project('s)? )?(annual )?(work ?plans?|monitoring and (evaluation|implementation) plan|m&e plan)|",
  "\\bwork ?plans? (execution|implementation)|\\bphysical (implementation|execution) (rate|status)|\\bdisbursement rate|",
  "\\b(progress|annual|monitoring|evaluation|m&e|supervision) reports? (produced|submitted|transmitted|prepared)|",
  "\\bnumber of (monitoring|evaluation|m&e|monitoring and evaluation|monitoring/evaluation|progress|annual) reports")
rc_management <- function(metric_stated, stated = "", quote = "") {
  x <- tolower(.rc_norm(paste(metric_stated, stated)))
  if (grepl(RC_MANAGEMENT, x, perl = TRUE)) "a figure of the project's own management (work plan, monitoring plan, reports, disbursement), not a result" else ""
}

rc_indirect <- function(quote, value) {
  pre <- .rc_pre(quote, value, 70)
  m <- regexpr("\\bindirect(ly)?\\b[^.;]*$", pre, perl = TRUE)
  if (m < 0) return(FALSE)
  tail <- substr(pre, m, nchar(pre))
  !grepl("\\b(total|direct and indirect|both direct|bringing)\\b", tail, perl = TRUE)
}

rc_sex_group <- function(text) {
  x <- tolower(.rc_norm(text))
  w <- grepl("\\b(women|woman|female|females|girls)\\b", x); m <- grepl("\\b(men|man|male|males|boys)\\b", x)
  if (w && !m) "women" else if (m && !w) "men" else ""
}

# the funder that publishes the document family (the project's own source funder), from the file name
rc_source_funder <- function(doc) {
  d <- tolower(basename(as.character(doc %||% "")))
  if (startsWith(d, "af_")) "Adaptation Fund AF" else if (startsWith(d, "gef_")) "Global Environment Facility GEF" else
  if (startsWith(d, "gcf_")) "Green Climate Fund GCF" else if (startsWith(d, "worldbank_")) "World Bank IDA IBRD" else
  if (startsWith(d, "afdb_")) "African Development Bank AfDB ADF" else if (startsWith(d, "cif_")) "Climate Investment Funds CIF" else ""
}
