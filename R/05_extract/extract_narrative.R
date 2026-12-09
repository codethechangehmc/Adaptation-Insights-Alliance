##############################################################################
# extract_narrative.R - the results stated in running text, read IN ORDER with
# a running list of the results found so far (nar-v2.0, 18 Nov 2026).
#
# nar-v1 read the passages of a document separately and in parallel. It found
# the results (93% of the gold results) but could not organise them: no
# passage knew what the others had found, so a result stated in the summary,
# in its chapter and in an annex came back three times, and a detail came back
# as a result. A reader does four things that v1 did not, and v2 does them:
#   A. one running list for the whole document: each passage is read with the
#      results found so far, and each figure is first compared with them
#      (new result, detail of result N, repeat of N, second value of N);
#   B. a figure is read with everything attached to it: the unit is the block
#      (a bullet with its sub-bullets, the lines of a small table), not the
#      sentence (00_shared/narrative_blocks.R);
#   C. arithmetic is checked: figures that add up to a result are its parts
#      (in the harmoniser, arith_parts());
#   D. sections are read in a useful order: the results tables first (they
#      are the results of the general pass, the list starts with them), then
#      the body of the document, and the opening pages (summary) last, where
#      a figure is a repeat unless it is new.
# The quote of a row is its block, copied by code; the value must be printed
# in it. Links are carried by row number (link_no), never by matching text.
# A second value of a result is not a row: it goes to the notes of the row
# that stands (also_gives). A result has a number: nothing else is returned.
#
#   EXTRACT_OUT_DIR=<run folder> Rscript R/05_extract/extract_narrative.R <manifest.csv>
#   EXTRACT_REPLAY=<dir>       no model call: read the saved s1nar2_*.json answers
#   NARRATIVE_DRY=1            no model call: list the blocks and passages only
#   EXTRACT_MODEL=...          model (default gpt-6.1-terra; REASONING_EFFORT, default medium)
#   NARRATIVE_NUMBER_FROM=n    number the rows of this pass from n (for a test
#                              that reuses a saved intervention pass)
# Run after extract_verbatim.R and before extract_interventions.R.
##############################################################################

suppressPackageStartupMessages({ library(ellmer); library(pdftools); library(jsonlite); library(readr) })

MODEL <- Sys.getenv("EXTRACT_MODEL", "gpt-6.1-terra")
REASONING_EFFORT <- Sys.getenv("REASONING_EFFORT", "medium")   # set in every call (9 Dec 2026): gpt-5-mini and gpt-5 were retired on 11 Dec 2026, and newer models do not all default to medium
PROMPT_VERSION <- "nar-v3.2"   # v3.2 (20 Nov 2026): the implementation rate of the work plan or monitoring plan is not a result. v3.1 (20 Nov 2026, after test run 16): a figure of another indicator on the same subject is a new result, not a second value; applications to a call are not results. v3.0 (20 Nov 2026): the prompts are rewritten and moved to 00_shared/prompts_extraction.R, following the OpenAI GPT-5 and Anthropic prompting guidance: one system prompt with the rules of evidence, the document first and the task last, XML tags around the document and around what the code hands over, plain sentences without capitals, every rule stated once, an empty field always allowed. Contradictions removed (results without a number are no longer asked for; two values for one result are two entries, not a note; value_type marks a figure that turns out not to be an achieved value, and the code removes it).Same fields as before. v2.4 (20 Nov 2026): a figure achieved by another funder's or programme's operation is not this project's result. v2.3 (19 Nov 2026): a one-sentence statement per figure, and units that name what is counted. v2.2 (18 Nov 2026, after test run 8): people first; the lines of an annex list under a total are not results. v2.1 (18 Nov 2026): a figure for one site or one item, with no printed total, is a result of its own (rule set by Lolita); a run on some documents keeps the rows this pass wrote for the others. v2.0 (18 Nov 2026): read in order with a running list of results; blocks, not sentences; summary pages last; links by row number. v1.2: passages read separately, candidates judged one by one.
REPLAY <- Sys.getenv("EXTRACT_REPLAY", "")
DRY <- nzchar(Sys.getenv("NARRATIVE_DRY", ""))
CHUNK_CHARS <- as.integer(Sys.getenv("NARRATIVE_CHUNK_CHARS", "16000"))
NUMBER_FROM <- as.integer(Sys.getenv("NARRATIVE_NUMBER_FROM", "0"))
if (!nzchar(Sys.getenv("OPENAI_API_KEY")))
  for (p in c(file.path(Sys.getenv("OneDrive"), "Documents", ".Renviron"), file.path(Sys.getenv("USERPROFILE"), "Documents", ".Renviron")))
    if (file.exists(p)) { readRenviron(p); break }
stopifnot("OPENAI_API_KEY not set" = nzchar(Sys.getenv("OPENAI_API_KEY")) || nzchar(REPLAY) || DRY)

args <- commandArgs(trailingOnly = TRUE)
stopifnot("give a manifest CSV (project_code,pdf,focus)" = length(args) == 1 && grepl("\\.csv$", args[1]))
mf <- read.csv(args[1], stringsAsFactors = FALSE); mf[is.na(mf)] <- ""
if (!"focus" %in% names(mf)) mf$focus <- ""
if (!"family" %in% names(mf)) mf$family <- ""
full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- if (length(full)) normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", "..")) else getwd()
OUT_DIR <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction"))
`%||%` <- function(x, y) if (is.null(x)) y else x
for (f in c("paths.R", "clean_fields.R", "results_rank.R", "doc_families.R", "family_modules.R", "narrative_candidates.R", "narrative_blocks.R", "llm_retry.R"))
  source(file.path(REPO, "R", "00_shared", f))
RAW_DIR <- file.path(OUT_DIR, "raw"); dir.create(RAW_DIR, recursive = TRUE, showWarnings = FALSE)

S1_FILE <- local({ f <- Sys.getenv("S1_RESULTS_CSV", "")
  if (!nzchar(f)) { c <- sort(list.files(OUT_DIR, "^session1_results_.*\\.csv$", full.names = TRUE)); f <- if (length(c)) c[length(c)] else "" }; f })
stopifnot("no session1_results_*.csv in the run folder: run extract_verbatim.R first" = nzchar(S1_FILE) && file.exists(S1_FILE))
S1 <- read.csv(S1_FILE, check.names = FALSE, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8"); S1[is.na(S1)] <- ""
for (cc in c("link_no", "also_gives")) if (!cc %in% names(S1)) S1[[cc]] <- rep("", nrow(S1))   # 20 Nov 2026: a run with no result at all
# a second run starts again from the general pass, for the documents of this manifest only
.here <- S1$document %in% basename(mf$pdf)
S1 <- S1[!(grepl("^nar-", S1$prompt_version) & .here), , drop = FALSE]
S1$also_gives[S1$document %in% basename(mf$pdf)] <- ""
cat("results of the general pass:", S1_FILE, "(", nrow(S1), "rows )\n")

digest_path <- function(x) sprintf("%08x", sum(utf8ToInt(x) * seq_along(utf8ToInt(x)) %% 97))
read_doc <- function(path) {
  if (nchar(path) > 250) { short <- file.path(tempdir(), paste0("x", substr(digest_path(path), 1, 8), ".pdf"))
    ok <- suppressWarnings(file.copy(paste0("\\\\?\\", gsub("/", "\\\\", path)), short, overwrite = TRUE)); if (!ok) ok <- file.copy(path, short, overwrite = TRUE)
    stopifnot("could not copy long-path PDF" = ok); path <- short }
  pdf_text(path)
}
gs <- function(v) if (is.null(v) || !length(v) || is.na(v[1])) "" else trimws(as.character(v[1]))
sq <- function(x) trimws(gsub("[[:space:]]+", " ", as.character(x)))
as_list_rows <- function(x) { if (is.null(x)) return(list()); if (is.data.frame(x)) return(lapply(seq_len(nrow(x)), function(i) as.list(x[i, , drop = FALSE]))); x }

MID_RX <- "mid-?term|\\bmtr\\b|interim|mi-parcours"
is_mid <- grepl(MID_RX, tolower(basename(mf$pdf)))
skip_mid <- vapply(seq_len(nrow(mf)), function(i) is_mid[i] && any(mf$project_code == mf$project_code[i] & nzchar(mf$project_code[i]) & !is_mid), logical(1))

# The system prompt and the user turn of the reading step are in
# 00_shared/prompts_extraction.R (20 Nov 2026); the answer form stays here.
source(file.path(REPO, "R", "00_shared", "prompts_extraction.R"))

ROLES <- c("new result", "part of", "other measure of", "repeat of", "second value of", "not a result")
WHYS <- c("", "target, plan or baseline", "includes the works of partners or another programme", "rate against a target or completion rate",
          "budget, cost or co-financing", "figure of an economic model or scenario", "attendance at one event", "running of the project",
          "context statistic", "evaluation method", "a dimension of one item (depth, length of each)", "not a figure of an achievement")
ANSWER <- type_object(
  items = type_array(description = "One item per figure of a block that reports something the project did or changed, in the order of the passage. A total before its parts.",
    items = type_object(
      item = type_integer("Your own running number for this item: 1, 2, 3 ..."),
      block = type_string("The identifier of the block that prints the figure (B12)."),
      value = type_string("The NUMBER as digits, exactly the figure printed in the block, keeping its decimals: 14325, not '14,325'; 4700000 for '4.7 million'. Never a figure you computed."),
      unit = type_string("Counting unit in the document's words ('farmers', 'ha', 'ml'). For a percentage, % followed by what it is a percentage of ('% of households'). Empty if none."),
      what = type_string("What is counted, in the document's own words, short and specific (include the site or group when the figure is for one)."),
      statement = type_string("One sentence that a reader who has not seen the document understands on its own: what was achieved or counted, the value with its unit, for whom or where, and when, in the document's words. For a row of a results table, name the indicator and say whether the value is the end-of-project, mid-term or a dated value, with the target when the row gives it ('Farmers adopting climate-smart practices: 73,052 at completion, against a target of 59,103'). Never a pointer word ('these', 'the same', 'of which') and never a copied table row."),
      role = type_enum(values = ROLES, description = "The role of the figure, after comparing it with the results found so far."),
      of = type_string("For 'part of', 'other measure of', 'repeat of', 'second value of': the identifier of the result it belongs to (R12, N4) or of an earlier item of this answer (i3). Empty for 'new result' and 'not a result'."),
      why = type_enum(values = WHYS, description = "Only for 'not a result': the reason. Empty otherwise."),
      baseline = type_string("The value BEFORE for this same figure, as digits, only when the block prints it. Empty otherwise."),
      target = type_string("The target for this same figure, as digits, only when the block prints it. Empty otherwise."),
      year = type_string("The year the value was measured, when printed beside it. Empty otherwise."),
      qualifier = type_string("The qualifying word(s) printed on the figure ('about', 'over', 'nearly'). Empty when exact."),
      category = type_enum(values = c("reach_people", "physical_quantity", "effect_rate", "institutional", "other"), description = "reach_people = people, households, jobs; physical_quantity = land, water, production, animals, length, structures; effect_rate = a rate, yield, income, price, time; institutional = plans, organisations, systems, services."))),
  blocks_without_result = type_array(description = "Every block for which you gave no item, with the reason. Every block of the list is either here or in 'items'.",
    items = type_object(block = type_string("The identifier of the block."), why = type_enum(values = WHYS[-1], description = "Why the block reports no result."))))

narr_tok <- function(x) { w <- strsplit(gsub("[^a-z0-9]+", " ", tolower(x)), " ")[[1]]
  unique(w[nchar(w) > 2 & !w %in% c("the", "and", "for", "with", "from", "that", "this", "were", "was", "number", "total", "project", "des", "les", "pour") & !grepl("^[0-9]+$", w)]) }
# same value, unit that agrees, and a distinctive figure or wording that agrees: stated again
is_repeat <- function(v, unit, what, page, reg) {
  if (!nrow(reg)) return(NA_integer_)
  k <- which(!is.na(reg$num) & abs(reg$num - v) <= 1e-9 * max(1, abs(v)))
  if (!length(k)) return(NA_integer_)
  us <- unit_standard(unit, as.character(v)); dg <- gsub("[^0-9]", "", format(v, scientific = FALSE)); a <- narr_tok(what)
  for (j in k) {
    uj <- reg$unit_std[j]
    if (us != uj && !(us %in% c("", "number") || uj %in% c("", "number"))) next
    b <- narr_tok(reg$what[j]); ov <- if (length(a) && length(b)) length(intersect(a, b)) / min(length(a), length(b)) else 0
    if ((nchar(dg) >= 4 && !grepl("00$", dg) && us != "%" && ov >= 0.2) || ov >= 0.6) return(j)
  }
  NA_integer_
}

audit_all <- list(); new_rows <- list(); notes_s1 <- list()
for (i in seq_len(nrow(mf))) {
  pdf <- mf$pdf[i]; pcode <- mf$project_code[i]; doc_file <- basename(pdf); doc_name <- tools::file_path_sans_ext(doc_file)
  cat("\n==", if (nzchar(pcode)) paste0(pcode, " - "), doc_name, "==\n")
  if (skip_mid[i]) { cat("  mid-term document of a project that has a final document: not read by this pass\n"); next }
  pages <- tryCatch(read_doc(pdf), error = function(e) { cat("  could not read the PDF:", conditionMessage(e), "\n"); NULL }); if (is.null(pages)) next
  module <- module_for(pages, mf$family[i]); sel <- select_pages(pages, module, mf$focus[i])
  rfp <- tryCatch(rf_pages(pages, module), error = function(e) integer(0))
  blk <- narr_blocks(pages, sel)
  mine <- S1[S1$document == doc_file & (!nzchar(pcode) | S1$project_code_hint == pcode), , drop = FALSE]
  mp <- suppressWarnings(as.integer(mine$page))
  known_at <- function(p) { k <- which(!is.na(mp) & abs(mp - p) <= 1); v <- suppressWarnings(as.numeric(unlist(c(mine$value[k], mine$baseline[k], mine$target[k])))); c(v[!is.na(v)], unlist(lapply(mine$disaggregated[k], quote_numbers))) }
  fresh <- vapply(seq_len(nrow(blk)), function(k) { tk <- narr_content_numbers(blk$text[k]); kn <- known_at(blk$page[k])
    any(vapply(tk, function(t) { r <- .num_readings(t); r <- r[!is.na(r)]; !any(r %in% kn) }, logical(1))) }, logical(1))
  on_table <- blk$page %in% rfp
  blk$status <- ifelse(on_table, "on a results-table page (read as a table by the general pass)", ifelse(!fresh, "figures already extracted", "to read"))
  blk$verdict <- ""; blk$project <- pcode; blk$document <- doc_file
  todo <- blk[blk$status == "to read", , drop = FALSE]
  cat("  pages:", length(pages), "| family:", module$family, "| blocks:", nrow(blk), "| on results-table pages:", sum(on_table), "| already extracted:", sum(blk$status == "figures already extracted"), "| to read:", nrow(todo), "\n")
  if (!nrow(todo)) { audit_all[[length(audit_all) + 1]] <- blk; next }
  # D. the body first, the opening pages (summary) last
  cut <- max(1L, ceiling(0.15 * length(pages)))
  pg <- sort(unique(todo$page)); pg <- c(pg[pg > cut], pg[pg <= cut])
  chunks <- list(); cur <- integer(0); n <- 0
  for (p in pg) { if (length(cur) && (n + nchar(pages[p]) > CHUNK_CHARS || abs(p - cur[length(cur)]) > 3 || (p <= cut) != (cur[1] <= cut))) { chunks[[length(chunks) + 1]] <- cur; cur <- integer(0); n <- 0 }
    cur <- c(cur, p); n <- n + nchar(pages[p]) }
  if (length(cur)) chunks[[length(chunks) + 1]] <- cur
  cat("  passages:", length(chunks), "(read one after the other)\n")
  if (DRY) { audit_all[[length(audit_all) + 1]] <- blk; next }

  # A. the running list: it starts with the results of the general pass (none for some documents: 19 Nov 2026 fix)
  reg <- data.frame(id = if (nrow(mine)) paste0("R", mine$result_no_doc) else character(0), no = mine$result_no_doc, num = suppressWarnings(as.numeric(mine$value)), value = mine$value, unit = mine$unit_stated,
                    unit_std = vapply(seq_len(nrow(mine)), function(k) unit_standard(mine$unit_stated[k], mine$value[k]), character(1)),
                    what = sq(ifelse(nzchar(mine$metric_stated), mine$metric_stated, mine$result_quote)), page = mine$page, parent = rep("", nrow(mine)), stringsAsFactors = FALSE)
  reg <- reg[!is.na(reg$num), , drop = FALSE]
  next_no <- max(suppressWarnings(max(c(0, as.integer(mine$result_no_doc)), na.rm = TRUE)), NUMBER_FROM - 1L); n_new <- 0
  blank <- setNames(as.list(rep("", ncol(S1))), names(S1))
  sys <- nar_system(module$label, module$traps)
  fam_note <- module$notes$results %||% ""
  reg_text <- function() {
    top <- reg[!nzchar(reg$parent), , drop = FALSE]
    if (!nrow(top)) return("(none yet)")
    det <- vapply(top$id, function(x) { k <- reg[reg$parent == x, , drop = FALSE]; if (nrow(k)) paste0(" [details: ", paste(head(paste(k$value, k$unit), 8), collapse = "; "), if (nrow(k) > 8) " ..." else "", "]") else "" }, character(1))
    paste(sprintf("%s | %s%s | %s | p.%s%s", top$id, top$value, ifelse(nzchar(top$unit), paste0(" ", top$unit), ""), substr(top$what, 1, 95), top$page, det), collapse = "\n")
  }
  raw_file <- function(k, again = FALSE) file.path(if (nzchar(REPLAY)) REPLAY else RAW_DIR,
    paste0("s1nar2_", if (nzchar(pcode)) paste0(safe_name(pcode), "_") else "", substr(doc_name, 1, 46), "_", gsub("[^a-z0-9]+", "-", tolower(MODEL)), "_passage", k, if (again) "_again" else "", ".json"))
  ask <- function(pp, ids, k, again = FALSE) {
    if (nzchar(REPLAY)) { f <- raw_file(k, again); return(if (file.exists(f)) jsonlite::read_json(f, simplifyVector = FALSE) else NULL) }
    cc <- todo[todo$id %in% ids, , drop = FALSE]
    # prompts_extraction.R: the passage, the running list, the blocks, then the task
    prompt <- nar_user(passage_text = paste0("[page ", pp, "]\n", pages[pp], collapse = "\n\n"),
      page_from = min(pp), page_to = max(pp), n_pages = length(pages), opening = max(pp) <= cut,
      results_so_far = reg_text(), n_results = sum(!nzchar(reg$parent)),
      blocks = paste(sprintf("%s | p.%s | %s", cc$id, cc$page, cc$text), collapse = "\n"), n_blocks = nrow(cc),
      focus = mf$focus[i], family_note = fam_note)
    t0 <- Sys.time()
    r <- llm_try(function() chat_openai(model = MODEL, api_args = list(reasoning_effort = REASONING_EFFORT), system_prompt = sys)$chat_structured(prompt, type = ANSWER, convert = FALSE), label = paste("  passage", k))
    if (inherits(r, "error")) { cat("    passage", k, "failed:", substr(conditionMessage(r), 1, 90), "\n"); r <- NULL }
    if (!is.null(r)) write_json(r, raw_file(k, again), auto_unbox = TRUE, pretty = TRUE, null = "null")
    cat(sprintf("    passage %d%s (pages %d to %d, %d blocks): %ss\n", k, if (again) " again" else "", min(pp), max(pp), nrow(cc), round(as.numeric(difftime(Sys.time(), t0, units = "secs")))))
    r
  }
  cnt <- c(new = 0, part = 0, other = 0, rep = 0, second = 0, notres = 0, dropped = 0); drop_why <- character(0)
  bump <- function(k) cnt[k] <<- cnt[k] + 1
  fold <- function(a, ids) {
    acc <- character(0)                                   # item number -> identifier on the list
    for (it in as_list_rows(a$items)) {
      bid <- gs(it$block); if (!bid %in% ids) next
      bt <- blk$text[blk$id == bid][1]; bp <- blk$page[blk$id == bid][1]; role <- gs(it$role)
      mark <- function(s) blk$verdict[blk$id == bid] <<- paste0(blk$verdict[blk$id == bid], if (nzchar(blk$verdict[blk$id == bid])) "; " else "", s)
      if (role == "not a result") { bump("notres"); mark(paste0("not a result: ", gs(it$why))); next }
      v <- clean_number(gs(it$value))$value; vn <- suppressWarnings(as.numeric(v))
      if (!nzchar(v) || is.na(vn) || !value_in_quote(v, bt)) { bump("dropped"); drop_why <<- c(drop_why, "value not printed in its block"); mark(paste0("returned ", gs(it$value), ": not printed in the block")); next }
      what <- gs(it$what); unit <- clean_unit(gs(it$unit), v); us <- unit_standard(unit, v)
      # the identifier it points at
      o <- toupper(gsub("[^A-Za-z0-9]", "", gs(it$of))); tg <- NA_integer_
      if (grepl("^I[0-9]+$", o)) { o2 <- acc[sub("^I", "", o)]; o <- if (length(o2) && !is.na(o2)) unname(o2) else "" }
      if (nzchar(o)) { tg <- match(o, reg$id); if (!is.na(tg) && nzchar(reg$parent[tg])) tg <- match(reg$parent[tg], reg$id) }
      if (role %in% c("repeat of", "second value of") && !is.na(tg)) {
        same <- abs(reg$num[tg] - vn) <= 1e-9 * max(1, abs(vn))
        if (role == "repeat of" || same) { bump("rep"); mark(paste0("repeat of ", reg$id[tg], " (", v, ")")) }
        else { bump("second"); mark(paste0("second value of ", reg$id[tg], " (", v, ")"))
          notes_s1[[length(notes_s1) + 1]] <<- c(doc_file, reg$no[tg], paste0("The document also gives ", v, if (nzchar(unit)) paste0(" ", unit) else "", " (PDF p. ", bp, ").")) }
        acc[gs(it$item)] <- reg$id[tg]; next
      }
      # the code's own look at the list: a figure stated again is not written twice
      rp <- is_repeat(vn, unit, what, bp, reg)
      if (!is.na(rp) && !(role %in% c("part of", "other measure of") && !is.na(tg) && reg$id[rp] != reg$id[tg])) {
        bump("rep"); mark(paste0("repeat of ", reg$id[rp], " (", v, "), found by the check on value, unit and wording"))
        acc[gs(it$item)] <- reg$id[if (nzchar(reg$parent[rp])) match(reg$parent[rp], reg$id) else rp]; next }
      rel <- ""
      if (role %in% c("part of", "other measure of") && !is.na(tg)) {
        ut <- reg$unit_std[tg]; loose <- us == ut || (us %in% c("", "number") && ut %in% c("", "number"))
        if (role == "part of" && us != "%" && (!loose || vn > reg$num[tg] * 1.0001)) rel <- if (!loose && us %in% c("people", "households", "jobs")) "other measure of" else ""
        else rel <- role
      }
      pos <- regexpr(gsub(",", "", v), gsub(",", "", bt), fixed = TRUE)
      w <- not_result_by_rule(v, us, c(what, substr(bt, max(1, pos - 90), min(nchar(bt), pos + 160))))
      if (!nzchar(rel) && nzchar(w)) { bump("dropped"); drop_why <<- c(drop_why, w); mark(paste0("returned ", v, ": ", w)); next }
      g <- results_gate(list(list(value = v, metric_stated = what, unit_stated = unit, category = gs(it$category), result_quote = bt, page = bp, value_type = "achieved",
                                  target = gs(it$target), status = if (vn == 0) "not achieved" else "")), module$id, pages)
      if (!length(g)) { bump("dropped"); drop_why <<- c(drop_why, "not a result by the shared rules"); mark(paste0("returned ", v, ": not a result by the shared rules")); next }
      chk <- function(x) { x <- clean_number(gs(x))$value; if (nzchar(x) && value_in_quote(x, paste(bt, pages[bp]))) x else "" }
      yr <- regmatches(gs(it$year), regexpr("(19|20)[0-9]{2}", gs(it$year))); tgv <- chk(it$target)
      next_no <<- next_no + 1; n_new <<- n_new + 1; id <- paste0("N", n_new)
      r <- blank
      lst <- list(value = v, metric_stated = what, statement = gs(it$statement), unit_stated = unit, indicator_level = "narrative", status = if (vn == 0) "not achieved" else if (nzchar(tgv)) "" else "no target stated",
          value_type = "achieved", category = gs(it$category), project_total = "unknown", in_summary = "no", scope = "", page = as.character(bp), result_quote = bt,
          value_qualifier = gs(it$qualifier), baseline = chk(it$baseline), target = tgv, year = if (length(yr)) yr else "", qualitative = "no", relation = rel,
          part_of = if (nzchar(rel)) reg$what[tg] else "", link_no = if (nzchar(rel)) reg$no[tg] else "", quote_check = "verified", value_check = "verified")
      for (nm in names(lst)) if (nm %in% names(r)) r[[nm]] <- lst[[nm]]
      r$project_code_hint <- pcode; r$document <- doc_file; r$result_no_doc <- as.character(next_no); r$prompt_version <- PROMPT_VERSION; r$model <- MODEL
      new_rows[[length(new_rows) + 1]] <<- as.data.frame(r, stringsAsFactors = FALSE, check.names = FALSE)
      reg <<- rbind(reg, data.frame(id = id, no = as.character(next_no), num = vn, value = v, unit = unit, unit_std = us, what = what, page = as.character(bp), parent = if (nzchar(rel)) reg$id[tg] else "", stringsAsFactors = FALSE))
      acc[gs(it$item)] <- id
      bump(if (rel == "part of") "part" else if (rel == "other measure of") "other" else "new")
      mark(paste0(if (nzchar(rel)) paste0(rel, " ", reg$id[tg]) else "new result", ": ", v, " ", unit))
    }
    for (b in as_list_rows(a$blocks_without_result)) { bid <- gs(b$block); if (bid %in% ids && !nzchar(blk$verdict[blk$id == bid][1])) blk$verdict[blk$id == bid] <<- paste0("no result: ", gs(b$why)) }
  }
  for (k in seq_along(chunks)) {
    pp <- chunks[[k]]; ids <- todo$id[todo$page %in% pp]
    a <- ask(pp, ids, k); if (!is.null(a)) fold(a, ids)
    left <- ids[!nzchar(blk$verdict[match(ids, blk$id)])]
    if (length(left)) { a2 <- ask(pp, left, k, again = TRUE); if (!is.null(a2)) fold(a2, left) }       # a block left without a verdict is asked again, once
  }
  blk$verdict[blk$status == "to read" & !nzchar(blk$verdict)] <- "NO VERDICT from the model"
  cat(sprintf("  new results %d | parts %d | other measures %d | repeats not written %d | second values noted %d | not results %d | not kept %d | blocks without a verdict %d\n",
              cnt["new"], cnt["part"], cnt["other"], cnt["rep"], cnt["second"], cnt["notres"], cnt["dropped"], sum(blk$verdict == "NO VERDICT from the model")))
  if (length(drop_why)) { tb <- table(drop_why); cat(paste0("  not kept: ", paste(sprintf("%d %s", as.integer(tb), names(tb)), collapse = "; "), "\n")) }
  audit_all[[length(audit_all) + 1]] <- blk
}

stamp <- format(Sys.time(), "%Y%m%d_%H%M")
audit <- if (length(audit_all)) do.call(rbind, audit_all) else NULL
if (!is.null(audit)) { af <- file.path(OUT_DIR, paste0("narrative_blocks_", stamp, ".csv"))
  write_csv(audit[, c("project", "document", "id", "page", "kind", "status", "verdict", "text")], af); cat("\nblocks and verdicts:", af, "(", nrow(audit), "blocks )\n") }
if (!DRY) {
  keep_copy <- file.path(RAW_DIR, sub("\\.csv$", "_before_narrative.csv", basename(S1_FILE)))
  if (!file.exists(keep_copy)) write.csv(S1[, setdiff(names(S1), c("link_no", "also_gives")), drop = FALSE], keep_copy, row.names = FALSE, na = "", fileEncoding = "UTF-8")
  out <- if (length(new_rows)) rbind(S1, do.call(rbind, new_rows)[, names(S1), drop = FALSE]) else S1
  for (nt in notes_s1) { k <- which(out$document == nt[1] & out$result_no_doc == nt[2]); if (length(k)) out$also_gives[k[1]] <- sq(paste(out$also_gives[k[1]], nt[3])) }
  write.csv(out, S1_FILE, row.names = FALSE, na = "", fileEncoding = "UTF-8")
  cat("results written to", S1_FILE, ":", length(new_rows), "row(s) added;", sum(nzchar(out$also_gives)), "row(s) carry a note on a second value\n")
}
local({ tu <- tryCatch(ellmer::token_usage(), error = function(e) NULL)
  if (is.data.frame(tu) && nrow(tu)) { uf <- file.path(OUT_DIR, paste0("token_usage_narrative_", stamp, ".csv")); utils::write.csv(tu, uf, row.names = FALSE); cat("token usage:", uf, "\n") } })
