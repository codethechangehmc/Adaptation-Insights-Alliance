##############################################################################
# prompt_history.R - every version of the extraction prompts, with the actual
# text, pulled out of git.
#
# Two sheets, nothing else:
#   read me         how to read it
#   prompt history  one row per version per prompt block: what was going
#                   wrong, what changed, whether the fix went in the prompt or
#                   in code, and the prompt itself
#
# The prompt text is not retyped here. It is read out of the scripts as they
# stood at the commit that introduced each version, so it cannot drift from
# what actually ran. The notes on what went wrong are curated, from the commit
# log and the score files.
#
#   Rscript R/09_publish/prompt_history.R
##############################################################################

suppressPackageStartupMessages({ library(openxlsx) })

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", ".."), mustWork = TRUE)
source(file.path(REPO, "R", "00_shared", "paths.R"))

## ---- read the prompts out of git -------------------------------------------
git <- function(...) {
  o <- suppressWarnings(system2("git", c("-C", shQuote(REPO), ...),
                                stdout = TRUE, stderr = FALSE))
  if (is.null(o)) character(0) else o
}

# text from the "(" at or after `from` to its matching ")", ignoring quotes
balanced <- function(s, from) {
  i <- regexpr("(", substr(s, from, nchar(s)), fixed = TRUE)[1]
  if (i < 0) return("")
  i <- from + i - 1
  ch <- strsplit(substr(s, i, nchar(s)), "")[[1]]
  depth <- 0L; inq <- ""; esc <- FALSE
  for (k in seq_along(ch)) {
    c <- ch[k]
    if (esc) { esc <- FALSE
    } else if (c == "\\") { esc <- TRUE
    } else if (nzchar(inq)) { if (c == inq) inq <- ""
    } else if (c == '"' || c == "'") { inq <- c
    } else if (c == "(") { depth <- depth + 1L
    } else if (c == ")") { depth <- depth - 1L
      if (depth == 0L) return(paste(ch[seq_len(k)], collapse = "")) }
  }
  paste(ch, collapse = "")
}

# the literal strings inside an R paste(...) call, joined the way paste joins
strings_in <- function(block) {
  ch <- strsplit(block, "")[[1]]; out <- character(0)
  i <- 1L; n <- length(ch)
  while (i <= n) {
    if (ch[i] == '"' || ch[i] == "'") {
      q <- ch[i]; j <- i + 1L; buf <- character(0); esc <- FALSE
      while (j <= n) {
        d <- ch[j]
        if (esc) { buf <- c(buf, d); esc <- FALSE }
        else if (d == "\\") esc <- TRUE
        else if (d == q) break
        else buf <- c(buf, d)
        j <- j + 1L
      }
      out <- c(out, paste(buf, collapse = "")); i <- j + 1L
    } else i <- i + 1L
  }
  paste(out, collapse = " ")
}

prompt_blocks <- function(src) {
  res <- list()
  m <- regexpr("SYSTEM[ ]*<-[ ]*", src)
  if (m > 0) {
    after <- m + attr(m, "match.length")
    if (substr(src, after, after + 4) == "paste")
      res[["system prompt"]] <- strings_in(balanced(src, after))
    else {
      q <- regmatches(substr(src, after, after + 4000),
                      regexpr('^[ ]*"([^"\\\\]|\\\\.)*"', substr(src, after, after + 4000)))
      if (length(q)) res[["system prompt"]] <- strings_in(q)
    }
  }
  for (g in gregexpr("\n[ ]{0,4}[a-z_]+[ ]*=[ ]*list\\(", src)[[1]]) {
    if (g < 0) next
    nm <- sub("^\n[ ]*([a-z_]+).*$", "\\1",
              regmatches(src, regexpr("\n[ ]{0,4}[a-z_]+[ ]*=[ ]*list\\(",
                                      substr(src, g, nchar(src))))[1])
    nm <- sub("^\n[ ]*", "", sub("[ ]*=.*$", "", substr(src, g + 1, g + 40)))
    blk <- balanced(src, g)
    t <- regexpr("task[ ]*=[ ]*", blk)
    if (t < 0) next
    rest <- substr(blk, t + attr(t, "match.length"), nchar(blk))
    txt <- if (grepl("^[ ]*paste", rest)) strings_in(balanced(rest, 1)) else
      strings_in(regmatches(rest, regexpr('^[ ]*"([^"\\\\]|\\\\.)*"', rest)))
    if (length(txt) && nzchar(txt)) res[[paste(nm, "task")]] <- txt
  }
  k <- 0
  for (h in gregexpr("system_prompt[ ]*=[ ]*paste\\(", src)[[1]]) {
    if (h < 0) next
    k <- k + 1
    res[[paste0("coding instruction ", k)]] <- strings_in(balanced(src, h))
  }
  res
}

FILES <- c("R/05_extract/extract_verbatim.R", "R/extraction/extract_verbatim.R",
           "R/extract_verbatim.R",
           "R/05_extract/extract_interventions.R",      # since 16 Nov 2026 (was extract_locations.R)
           "R/06_harmonise/harmonize_interventions.R",  # since 16 Nov 2026 (was harmonize_locations.R)
           "R/05_extract/extract_locations.R", "R/extraction/extract_locations.R",
           "R/extract_locations.R",
           "R/archive/extract_general.R", "R/extraction/extract_general.R",
           "R/06_harmonise/harmonize.R", "R/extraction/harmonize.R",
           "R/06_harmonise/harmonize_locations.R", "R/extraction/harmonize_locations.R")

rows <- list(); seen <- character(0)
for (path in FILES) {
  log <- git("log", "--reverse", "--date=short", "--pretty=format:%H|%ad", "--", path)
  for (line in log) {
    if (!grepl("\\|", line)) next
    sha <- sub("\\|.*$", "", line); dt <- sub("^.*\\|", "", line)
    src <- paste(git("show", paste0(sha, ":", path)), collapse = "\n")
    if (!nzchar(trimws(src))) next
    v <- regmatches(src, regexpr('(PROMPT_VERSION|HARM_VERSION)[ ]*<-[ ]*"[^"]+"', src))
    if (!length(v)) next
    # the value between the quotes; a greedy ^.*" eats the whole match
    ver <- sub('^[^"]*"([^"]+)".*$', "\\1", v)
    script <- basename(path)
    key <- paste(script, ver)
    if (key %in% seen) next
    seen <- c(seen, key)
    for (nm in names(prompt_blocks(src))) {
      txt <- trimws(gsub("[[:space:]]+", " ", prompt_blocks(src)[[nm]]))
      if (nchar(txt) < 20) next
      rows[[length(rows) + 1L]] <- data.frame(
        version = ver, script = script, date = dt, component = nm,
        chars = nchar(txt), prompt_text = txt, stringsAsFactors = FALSE)
    }
  }
}
# A version that has run but is not committed yet is read from the working
# tree, so a paid run is never missing from the history (17 Nov 2026).
for (path in FILES[file.exists(file.path(REPO, FILES))]) {
  src <- paste(readLines(file.path(REPO, path), warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  v <- regmatches(src, regexpr('(PROMPT_VERSION|HARM_VERSION)[ ]*<-[ ]*"[^"]+"', src))
  if (!length(v)) next
  ver <- sub('^[^"]*"([^"]+)".*$', "\\1", v)
  script <- basename(path)
  key <- paste(script, ver)
  if (key %in% seen) next
  seen <- c(seen, key)
  pb <- prompt_blocks(src)
  for (nm in names(pb)) {
    txt <- trimws(gsub("[[:space:]]+", " ", pb[[nm]]))
    if (nchar(txt) < 20) next
    rows[[length(rows) + 1L]] <- data.frame(
      version = ver, script = script, date = paste0(format(Sys.Date()), " (not committed yet)"), component = nm,
      chars = nchar(txt), prompt_text = txt, stringsAsFactors = FALSE)
  }
}
P <- do.call(rbind, rows)
stopifnot("no prompts found in git history" = !is.null(P) && nrow(P) > 0)

## ---- did this block change from the version before it? ----------------------
ord <- c("v0.2-qc1", "s1-v0.3", "s1-v0.4", "s1-v0.5", "s1-v0.6", "s1-v0.7",
         "s1-v0.8", "s1-v0.9", "s1-v1.0", "s1-v1.1",
         "loc-v1.0", "loc-v1.1", "loc-v1.2", "loc-v1.3", "loc-v1.4",
         "s2-v0.3", "loc-s2-v1.0")
P$rank <- match(P$version, ord); P$rank[is.na(P$rank)] <- 99
P <- P[order(P$script, P$component, P$rank), ]
P$changed <- "first version"
for (i in seq_len(nrow(P))) {
  if (i == 1) next
  same <- P$script[i] == P$script[i - 1] && P$component[i] == P$component[i - 1]
  if (!same) { P$changed[i] <- "first version"; next }
  P$changed[i] <- if (identical(P$prompt_text[i], P$prompt_text[i - 1]))
    "unchanged" else "CHANGED"
}

## ---- what was going wrong, per version (curated) ---------------------------
why <- data.frame(rbind(
 c("v0.2-qc1","Rules written from the first hand audit of the gold standard: wrong years, report title used as project title, amounts in millions.","prompt"),
 c("s1-v0.3","First working two-session extraction.","prompt"),
 c("s1-v0.4","Early tuning against the gold standard.","prompt"),
 c("s1-v0.5","Long documents were cut at a character limit, so facts in the middle were never seen. A start year sat on page 191 of a 294 page evaluation. Short acronyms matched the wrong organisation.","prompt and code"),
 c("s1-v0.6","Years came from approval or extension dates. Amounts written as 1.71 million. Financing table row labels read as funders.","prompt"),
 c("s1-v0.7","Years still wrong on some projects. Co-implementing agencies named in the body missed. Predecessor programme figures pulled in. Account numbers used as the report id.","prompt and code"),
 c("s1-v0.8","Durations, meeting counts and disbursement rates were filling the three result slots.","prompt and code"),
 c("s1-v0.9","Budget and disbursed confused. French finance sections read badly. Report title still sometimes taken as project title.","prompt"),
 c("s1-v1.0","Indicator tables scramble when a PDF is turned into text, exactly where the numbers live.","prompt and code"),
 c("s1-v1.1","Team review: capitals in titles, document codes in titles, location count as a phrase, gender field left empty, decimals in results, the word percentage instead of a sign.","code"),
 c("loc-v1.0","First location specific extraction, one row per location, intervention and result.","prompt"),
 c("loc-v1.1","The enumeration step found 228 locations but the row step kept 74.","prompt and code"),
 c("loc-v1.2","A verified list of errors from reading the ten documents three ways.","prompt and code"),
 c("loc-v1.3","We had banned workshop counts as results, which contradicted the template's own example unit. Real results were being discarded.","prompt and code"),
 c("loc-v1.4","Beneficiary was often the delivering ministry rather than the people. Rationale was reworded rather than quoted. Coverage counts and rating scales recorded as results.","prompt and code"),
 c("s2-v0.3","The coding step could return a value that is not on the template list, and had to pick an option even when the extract stated nothing.","prompt and code"),
 c("loc-s2-v1.0","Location codes, subsector, beneficiary and result level all needed assigning from verbatim text without inventing codes.","code"),
 c("s1-v3.0","The template of 11 November 2026: one row per result, with baseline, target, year, the qualifier on the figure and sub-group values; the rationale split into climatic, non-climatic and overall; GESI groups and approaches each with its own quote; budget basis and budget year.","prompt and code"),
 c("s1-v3.1","Review of the pilot v2 gold standard (17 Nov 2026). Beneficiary groups were listed against one sentence that named none of them. GEF forms added the approved grant to materialised co-financing and left finance empty when the grant was not printed. The results tables of Adaptation Fund and GCF evaluations were not recognised. The results filter rejected valid results by loose word matching (emissions, extension staff, financed, French words ending in -eur).","prompt and code"),
 c("s1-v3.2","First paid test run against the gold standard: 497 result rows for 224, of which 147 repeats, 73 parts of totals recorded as separate unlinked results, 13 not results (completion rates, zeros from empty cells); results in running text missed; beneficiary and GESI lists with entries not on the page.","prompt and code"),
 c("int-v1.1","Both passes extracted results, so the same result came out twice; an intervention was made of every activity (133 for 49).","prompt and code"),
 c("s2-v1.1","Budget basis 'unclear' on 7 of 8 projects; the borrower's ministry taken as lead of an AfDB form; new actors left 'unclear' instead of a proposed code; a final evaluation written before closing read as completed.","code"),
 c("int-s2-v1.2","Repeats and mid-term values counted as results; no way to record that a row is a part of another.","code"),
 c("int-v1.0","Interventions with their results nested, for the intervention-specific sheet of the 11 November template (replaces the location extraction).","prompt"),
 c("s2-v1.0","General sheet of the 11 November template: 54 columns, one row per project, a source column per field, proposed actor codes.","code"),
 c("int-s2-v1.0","Intervention sheet of the 11 November template: ids, project-specific location codes, coded fields, 47 columns with source columns.","code"),
 c("int-s2-v1.1","Pilot v2 review (17 Nov 2026): location_count taken from the model contradicted the coded locations; result year empty in some projects and filled in others; breakdowns by crop or type recorded as social disaggregation. Now: location count computed from this sheet (lowest level with a result), result year falls back to the closing year with a note, disaggregation is social only.","code")),
 stringsAsFactors = FALSE)
names(why) <- c("version", "what_was_going_wrong", "fixed_in")
effect <- c("v0.2-qc1"="first measurable baseline", "s1-v0.6"="round 2: 78% field agreement",
  "s1-v0.7"="round 5: 88% on the corrected gold", "s1-v1.1"="title mismatches 4 to 1",
  "loc-v1.0"="44% of gold locations, 27 of 60 rows", "loc-v1.1"="the biggest single gain in coverage",
  "loc-v1.3"="82% of gold locations, 47 of 60 rows", "loc-v1.4"="84% of gold locations, 50 of 60 rows",
  "s2-v0.3"="32 cells correctly left empty on the gold set",
  "s1-v3.1"="pilot v2 test run, 17 Nov 2026: 178 of the 224 numeric gold standard results found (79%); 319 results in the run are not in the gold standard; ids, years, countries, document type and evidence depth agree on 8 of 8 projects",
  "int-s2-v1.1"="pilot v2 test run: location count agrees on 4 of 8 projects",
  "s1-v3.2"="pilot v2 test run 2, 17 Nov 2026: rows 497 to 335 (gold standard 384), repeats 134 to 46, extras 114 to 61; but gold results found fell from 166 to 145 of 205 and no result without a number came through, because the intervention pass, which used to find results in the narrative, now only assigns the list it is given",
  "int-v1.1"="pilot v2 test run 2: 301 results assigned to interventions by number; 66 interventions where run 1 had 133 (gold standard 49)",
  "s2-v1.1"="pilot v2 test run 2: status and closure year agree on 8 of 8 projects (7 before), lead on 7 of 8 (5 before)",
  "int-s2-v1.2"="pilot v2 test run 2: 177 results that stand on their own and 158 linked rows (gold standard 219 and 165)",
  "int-v1.2"="pilot v2 test run 3 (partial, main extraction of run 2 reused), 17 Nov 2026: gold results with a number found 145 to 159 of 205 (run 1: 166); results without a number 0 to 8 of 14; but rows 335 to 431, repeats 46 to 58 and extras 61 to 116, of which 37 repeats and 49 extras in the one project with two documents (Morocco, mid-term and final)",
  "int-s2-v1.3"="pilot v2 test run 3: 266 results that stand on their own and 165 linked rows (gold standard 219 and 165); linked rows found 83 to 90 of 165",
  "int-s2-v1.4"="replay of run 3 without API call, 17 Nov 2026: rows 431 to 370, repeats 58 to 38, extras 116 to 81; gold results found 159 to 158 of 205, linked rows 90 to 85 of 165; 51 mid-term figures and 10 own deliverables set aside in results_set_aside.csv",
  "int-s2-v1.5"="replay of run 3 without API call, 17 Nov 2026: 11 rows whose value is not printed in their quote set aside (400868 for 40,868; a computed 3 hours; 30 ha beside a quote of 60 ha); rows 370 to 359, extras 81 to 78, gold results found 158 to 156 of 205 (two real results whose quote did not hold the value)",
  "int-v1.3"="measured together with int-v1.4 in pilot v2 test run 4 (the two were not run apart): see int-v1.4",
  "int-v1.4"="pilot v2 test run 4 (full run), 17 Nov 2026, against the gold standard of 207, 19 and 166: gold results with a number found 157 of 207 (replay of run 3 with the same harmoniser: 158); results without a number 8 of 19 (replay: 13); linked rows 83 of 166 (replay: 86); rows 355, repeats 34, extras 73 (replay: 359, 32, 70). No gain. The pass added fewer results of its own than under int-v1.2: with a number 65 to 38 over the nine documents (Kenya 11 to 0, Ethiopia 6 to 0), without a number 52 to 35 (Comoros 12 to 0). 44 of the 50 gold results missed were returned by neither pass. One run cannot tell the effect of the two prompt changes from the variation between two calls on the same document",
  "s1-v3.3"="pilot v2 test run 4 (measured together with s1-v3.4): the main pass returned 365 results with a number and 10 without, against 339 and 1 in run 2: it now returns results without a number, but few",
  "s1-v3.4"="pilot v2 test run 4: 9 values not printed in their quote set aside, against 11 in the replay of run 3: the sentence added to the prompt did not remove the fault, the check in the harmoniser does")
P <- merge(P, why, by = "version", all.x = TRUE)
P$measured_effect <- unname(effect[P$version]); P$measured_effect[is.na(P$measured_effect)] <- ""
P <- P[order(P$script, P$component, P$rank), ]

# one block at a time, versions in the order they happened, so a row's
# neighbours are the same instruction before and after
P <- P[order(P$script, P$component, P$rank), ]
P$step <- ave(seq_len(nrow(P)), paste(P$script, P$component), FUN = seq_along)
P$delta <- ""
for (i in seq_len(nrow(P))) {
  if (P$step[i] == 1) { P$delta[i] <- "-"; next }
  d <- P$chars[i] - P$chars[i - 1]
  P$delta[i] <- if (d == 0) "same" else sprintf("%+d", d)
}
P$block_label <- paste0(sub("[.]R$", "", P$script), ": ", P$component)

out <- data.frame(
  `Prompt block` = P$block_label,
  Step = P$step,
  Version = P$version,
  Date = P$date,
  `Changed?` = P$changed,
  Characters = P$chars,
  `Change in size` = P$delta,
  `What was going wrong` = P$what_was_going_wrong,
  `Fixed in` = P$fixed_in,
  `Measured effect` = P$measured_effect,
  `The prompt itself` = P$prompt_text,
  check.names = FALSE, stringsAsFactors = FALSE)

## ---- the workbook -----------------------------------------------------------
readme <- data.frame(` ` = c(
 "WHAT THIS IS",
 "Every version of the extraction prompts, with the actual text, and what each",
 "change was trying to fix.",
 "",
 "HOW TO READ IT",
 "One row per version per prompt block. A document is read by a system prompt",
 "plus one instruction per group of fields, so a version has several rows.",
 "Sort by 'Prompt block' to read one instruction down the versions and see how",
 "it grew. The 'Changed from previous' column marks where the text actually",
 "moved, so you can skip the versions where a block stayed the same.",
 "",
 "WHERE THE TEXT COMES FROM",
 "It is read out of the scripts as they stood at the commit that introduced each",
 "version, not retyped, so it cannot drift from what really ran.",
 "",
 "WHY 'FIXED IN' MATTERS",
 "A fix in code is deterministic and free, and it applies to old runs when they",
 "are reprocessed. A fix in the prompt costs a rerun of the documents. We move a",
 "rule into code whenever the answer is mechanical, which is why the later rows",
 "say code.",
 "",
 "THE THIRD KIND OF FIX",
 "Some disagreements could not be fixed either way, because the template does",
 "not say what the right answer is. Those became questions for the template",
 "owner. They are tracked in QC_Common_Mistakes.docx, not here.",
 "",
 "UNCOMMITTED VERSIONS AND SOURCE MODULES",
 "A version dated '(not committed yet)' is read from the scripts on disk: it has",
 "run but is not in git. The sheet 'source modules (current)' gives the notes",
 "each document type adds to the shared prompt (World Bank, AfDB, GEF, GCF,",
 "evaluations), as they stand on disk today.",
 "",
 "Rebuilt with: Rscript 07_Pipeline/R/09_publish/prompt_history.R"),
 check.names = FALSE, stringsAsFactors = FALSE)

wb <- createWorkbook()
hdr  <- createStyle(textDecoration = "bold", fgFill = "#DCE9F5", border = "bottom", valign = "top")
wrap <- createStyle(wrapText = TRUE, valign = "top")
boldc<- createStyle(textDecoration = "bold", valign = "top")
small<- createStyle(fontSize = 9, wrapText = TRUE, valign = "top")

addWorksheet(wb, "read me")
writeData(wb, "read me", readme)
setColWidths(wb, "read me", 1, 92)
addStyle(wb, "read me", boldc, rows = c(2, 6, 13, 17, 23), cols = 1, gridExpand = TRUE)

addWorksheet(wb, "prompt history")
writeData(wb, "prompt history", out, headerStyle = hdr, withFilter = TRUE)
setColWidths(wb, "prompt history", 1:11, c(34, 6, 13, 11, 16, 11, 13, 54, 16, 30, 120))
addStyle(wb, "prompt history", wrap, rows = 2:(nrow(out) + 1), cols = 1:10, gridExpand = TRUE)
addStyle(wb, "prompt history", small, rows = 2:(nrow(out) + 1), cols = 11, gridExpand = TRUE)
addStyle(wb, "prompt history", boldc, rows = 2:(nrow(out) + 1), cols = 1, gridExpand = TRUE)
# a line above each new block, so the groups are visible without reading
newblock <- which(out$Step == 1) + 1
addStyle(wb, "prompt history",
         createStyle(border = "top", borderColour = "#4472C4", borderStyle = "medium",
                     wrapText = TRUE, valign = "top"),
         rows = newblock, cols = 1:11, gridExpand = TRUE, stack = TRUE)
changed <- which(out[["Changed?"]] == "CHANGED") + 1
if (length(changed))
  addStyle(wb, "prompt history",
           createStyle(fgFill = "#FFF2CC", wrapText = TRUE, valign = "top"),
           rows = changed, cols = 5:7, gridExpand = TRUE, stack = TRUE)
freezePane(wb, "prompt history", firstActiveRow = 2, firstActiveCol = 4)
for (r in 2:(nrow(out) + 1)) setRowHeights(wb, "prompt history", r, 90)

## ---- the source modules as they stand ---------------------------------------
# Since s1-v2.0 most of what a document is told sits in its family module
# (R/05_extract/families/*.R), not in the shared prompt. The modules are read
# from the working tree, so this sheet shows what the next run will send.
fam_rows <- list()
fam_dir <- file.path(REPO, "R", "05_extract", "families")
for (ff in sort(list.files(fam_dir, "[.]R$", full.names = TRUE))) {
  env <- new.env(parent = globalenv())
  ok <- tryCatch({ sys.source(file.path(REPO, "R", "00_shared", "rf_table.R"), envir = env)
                   sys.source(ff, envir = env); TRUE }, error = function(e) FALSE)
  if (!ok || !exists("MODULE", envir = env)) next
  m <- get("MODULE", envir = env)
  parts <- c(m$notes, list(`traps (added to the system prompt)` = m$traps,
                           `results table: where it is looked for` = m$rf$patterns))
  for (nm in names(parts)) {
    tx <- trimws(gsub("[[:space:]]+", " ", paste(parts[[nm]], collapse = " ")))
    if (!nzchar(tx)) next
    fam_rows[[length(fam_rows) + 1L]] <- data.frame(`Source module` = m$id, `Document type` = m$label,
      `Field group` = nm, Characters = nchar(tx), `Text sent to the model` = tx,
      check.names = FALSE, stringsAsFactors = FALSE)
  }
}
if (length(fam_rows)) {
  FAM <- do.call(rbind, fam_rows)
  addWorksheet(wb, "source modules (current)")
  writeData(wb, "source modules (current)", FAM, headerStyle = hdr, withFilter = TRUE)
  setColWidths(wb, "source modules (current)", 1:5, c(22, 44, 30, 11, 140))
  addStyle(wb, "source modules (current)", wrap, rows = 2:(nrow(FAM) + 1), cols = 1:4, gridExpand = TRUE)
  addStyle(wb, "source modules (current)", small, rows = 2:(nrow(FAM) + 1), cols = 5, gridExpand = TRUE)
  freezePane(wb, "source modules (current)", firstActiveRow = 2, firstActiveCol = 4)
}

f <- file.path(RESULTS_DIR, "prompt_history.xlsx")
writable <- function(p) {
  if (!file.exists(p)) return(TRUE)
  con <- suppressWarnings(try(file(p, "ab"), silent = TRUE))
  if (inherits(con, "try-error")) return(FALSE)
  close(con); TRUE
}
if (!writable(f)) f <- sub("[.]xlsx$", format(Sys.time(), "_%Y%m%d_%H%M.xlsx"), f)
saveWorkbook(wb, f, overwrite = TRUE)
cat("written:", f, "\n")
cat("  versions:", length(unique(out$Version)),
    "| prompt blocks:", nrow(out),
    "| blocks that changed:", sum(out[["Changed?"]] == "CHANGED"), "\n")
