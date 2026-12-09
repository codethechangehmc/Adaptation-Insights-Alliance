##############################################################################
# family_modules.R - one family module per document type, shared by both
# Session 1 extractors (extract_verbatim.R and extract_interventions.R).
#
# Moved out of extract_verbatim.R on 16 Nov 2026 so that the intervention pass
# reads each source the way the general pass does: the same pages kept in a
# long document, the same results-table pages, the same notes per family.
# Needs REPO and doc_families.R (detect_family, family_info, FAMILY_IDS).
##############################################################################

# A source is not a family. The shared detector (00_shared/doc_families.R)
# names the family from the cover; each family has a module under
# R/05_extract/families/ that says which pages to keep, where its results
# table is and what its columns are called, and what to add to each prompt.
FAMILIES_DIR <- file.path(REPO, "R", "05_extract", "families")
load_module <- function(id) {
  f <- file.path(FAMILIES_DIR, paste0(id, ".R"))
  if (!file.exists(f)) f <- file.path(FAMILIES_DIR, "generic.R")
  env <- new.env(parent = globalenv())
  sys.source(f, envir = env)
  get("MODULE", envir = env)
}
module_for <- function(pages, family_hint = "") {
  fam <- if (nzchar(family_hint) && family_hint %in% FAMILY_IDS) family_hint
         else detect_family(pages)$family
  mod_id <- family_info(fam)$module
  if (identical(mod_id, "none")) {
    cat("  note: family", fam, "is a progress document or worksheet; read generically\n")
    mod_id <- "generic"
  }
  m <- load_module(mod_id); m$family <- fam; m
}

# Long documents are cut to the pages the module names, keeping the original
# [page N] numbers so citations and the fact-check stay valid. Short documents
# and modules without a page map keep every page.
select_pages <- function(pages, module, focus = "") {
  n <- length(pages)
  limit <- if (is.null(module$long_doc_pages)) 100 else module$long_doc_pages
  if (is.null(module$keep_pages) || n <= limit) return(rep(TRUE, n))
  keep <- module$keep_pages(pages, focus)
  keep[seq_len(min(12, n))] <- TRUE            # cover, identification block, TOC
  keep
}

# ------------------------------------------ results-table pages (per family) --
# The pages handed to rf_table.R and attached as images. Where the table sits
# differs by family: an annex at the end (World Bank), the body once (AfDB),
# or wherever the most column roles are named together (evaluator-written).
RF_MAX_IMG <- 10
# 17 Nov 2026 (pilot v2): evaluations name the same columns in other words -
# "Basic situation / Recent value" (Adaptation Fund, Morocco), "Finding at
# EoP" (GCF, Namibia) - and were not recognised as results tables.
rf_role_count <- function(low) vapply(low, function(t) sum(c(
  grepl("baseline|r.f.rence|situation de|basic situation|reference value", t),
  grepl("target|cible|objectif vis", t),
  grepl("actual|achiev|most recent|recent value|current value|finding at|level at|midterm level|r.alis|atteint|total actual", t),
  grepl("indicator|indicateur", t))), integer(1), USE.NAMES = FALSE)
# a table-of-contents page lists the section titles the patterns look for; it
# is never the table (the Ethiopia GEF form: detection started on page 2)
rf_is_toc <- function(low) vapply(low, function(t) {
  ln <- strsplit(t, "\n")[[1]]
  sum(grepl("\\.{6,}\\s*[0-9ivx]+\\s*$", ln)) >= 5
}, logical(1), USE.NAMES = FALSE)
RF_MAX_FIRST <- 14   # forms whose indicator tables run over many short pages
rf_pages <- function(pages, module) {
  low <- tolower(pages); rf <- module$rf
  hits <- grep(rf$patterns, low)
  hits <- hits[!rf_is_toc(low[hits])]
  if (!length(hits)) return(integer(0))
  roles <- rf_role_count(low)
  if (identical(rf$prefer, "first")) {
    start <- hits[1]
    win <- seq(start, min(length(pages), start + RF_MAX_IMG - 1))
    sel <- win[win == start | roles[win] >= 2 | win %in% hits]
    # a page before the first hit that names three column roles is a table too
    sel <- unique(c(which(roles >= 3 & !rf_is_toc(low)), sel))
    # the indicator tables may run past the window (GEF forms list one small
    # table per output): later hits are table pages too
    return(sort(head(unique(c(sel, setdiff(hits, sel))), RF_MAX_FIRST)))
  }
  if (identical(rf$prefer, "dense")) {
    cand <- hits[roles[hits] >= 3]
    if (!length(cand)) cand <- hits
    chosen <- head(cand[order(-roles[cand], cand)], RF_MAX_IMG)
    # a long matrix prints its header once (Namibia: 27 pages under one
    # header): the pages after the best header page continue the table
    if (length(chosen) < RF_MAX_IMG) {
      p <- chosen[1]
      while (length(chosen) < RF_MAX_IMG && p < length(pages)) {
        p <- p + 1
        if (!p %in% chosen) chosen <- c(chosen, p)
      }
    }
    return(sort(chosen))
  }
  ann <- if (!is.null(rf$annex_start)) grep(rf$annex_start, low) else integer(0)
  start <- if (length(ann)) ann[length(ann)] else hits[length(hits)]
  win <- seq(start, min(length(pages), start + RF_MAX_IMG - 1))
  extra <- if (!is.null(rf$extra_pages)) {
    e <- grep(rf$extra_pages, low); head(e[e >= start], 3)
  } else integer(0)
  sort(unique(c(win, extra)))
}


# ---------------------------------------- what the prompt says about the rows --
# The rows rf_table.R reads are handed to the model with their columns named.
# In a fixed form (World Bank, AfDB, GCF completion) a row is one printed line,
# so name and figures can be trusted together. In an evaluator's matrix the
# indicator names wrap over several lines and the reader can attach a name to
# the row above or below (seen on the Morocco PACCZO table, 17 Nov 2026): there
# the FIGURES of a row belong together, but the name has to be checked.
rf_table_note <- function(tbl, module) {
  shift <- isTRUE(module$rf$names_may_shift)
  paste0(
    "\n\nINDICATOR TABLE, COLUMNS ALREADY RESOLVED (",
    if (shift) paste0("the figures of each row belong together and their columns are named; ",
                      "the indicator NAME was rebuilt from wrapped lines and may belong to the ",
                      "row above or below - confirm every name against the page text or image ",
                      "before using it, and drop a row you cannot confirm")
    else paste0("authoritative for these rows - the page text flattens these tables and ",
                "loses which figure is which"),
    "):\n", paste(tbl, collapse = "\n"),
    "\n\nUse the value marked ACTUAL ACHIEVED as the result. Never use a ",
    "baseline or a target as a result: put the BASELINE and TARGET of the ",
    "same row in the baseline and target fields of that result. An ACTUAL ",
    "ACHIEVED of 0 IS a result - report it with status 'not achieved'.")
}
