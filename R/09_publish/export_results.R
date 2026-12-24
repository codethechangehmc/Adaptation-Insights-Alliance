##############################################################################
# export_results.R - publish a harmonised run into 05_Extraction_Results.
#
# Rewritten on 16 Nov 2026 for the 11 November template. Two files per run,
# in 05_Extraction_Results/<set>/:
#
#   <set>_template_<date>.xlsx   a COPY of the template with the two tables
#                                filled (tbl_project_general, tbl_intervention),
#                                calculated columns as formulas, dropdowns,
#                                comments and registers untouched
#                                (R/09_publish/write_template.py)
#   <set>_review_<date>.xlsx     the same rows with each value followed by its
#                                source (the document's words, the page, the
#                                fact-check verdict), a needs_review sheet, the
#                                proposed new actors and locations, and an
#                                about sheet saying which run it came from
#
#   Rscript R/09_publish/export_results.R                       newest run, set "latest"
#   Rscript R/09_publish/export_results.R --set=pilot_v2
#   Rscript R/09_publish/export_results.R --general=<harmonized_*.csv> --interventions=<interventions_harmonized_*.csv>
##############################################################################

suppressPackageStartupMessages({ library(openxlsx) })

full <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
REPO <- normalizePath(file.path(dirname(sub("^--file=", "", full[1])), "..", ".."), mustWork = TRUE)
source(file.path(REPO, "R", "00_shared", "paths.R"))
OUT <- Sys.getenv("EXTRACT_OUT_DIR", file.path(REPO, "outputs", "extraction"))
args <- commandArgs(trailingOnly = TRUE)
opt <- function(name, default = "") {
  hit <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(hit)) sub(paste0("^--", name, "="), "", hit[1]) else default
}
newest <- function(dir, pat) {
  fs <- list.files(dir, pattern = pat, full.names = TRUE)
  if (length(fs)) fs[which.max(file.mtime(fs))] else NA_character_
}
rd <- function(f) {
  d <- read.csv(f, stringsAsFactors = FALSE, colClasses = "character", check.names = FALSE)
  d[is.na(d)] <- ""; d
}
SET <- opt("set", "latest")
GEN <- opt("general", newest(OUT, "^harmonized_.*\\.csv$"))
INT <- opt("interventions", newest(file.path(OUT, "interventions"), "^interventions_harmonized_.*\\.csv$"))
stopifnot("no harmonized general sheet found" = !is.na(GEN) && file.exists(GEN),
          "no harmonized intervention sheet found" = !is.na(INT) && file.exists(INT))
gen <- rd(GEN); int <- rd(INT)
DEST <- opt("dest", file.path(RESULTS_DIR, SET))   # --dest=<folder> for a test run outside the team folder
dir.create(DEST, recursive = TRUE, showWarnings = FALSE)
stamp <- format(Sys.Date(), "%Y%m%d")

# ---- 1. the template copy -----------------------------------------------------
# the template is read in place by the writer (read only); a scratch copy of
# the two CSVs with plain names keeps the command line short
tmpl_out <- file.path(DEST, paste0(SET, "_template_", stamp, ".xlsx"))
py <- Sys.which("python"); if (!nzchar(py)) py <- Sys.which("python3")
status <- system2(py, c("-I", shQuote(file.path(REPO, "R", "09_publish", "write_template.py")),
                        shQuote(TEMPLATE_XLSX), shQuote(GEN), shQuote(INT), shQuote(tmpl_out)))
if (!identical(status, 0L)) stop("write_template.py failed (status ", status, ")")

# ---- 2. the review workbook: value, then its source ------------------------
tmpl_cols <- function(sheet) names(read.xlsx(TEMPLATE_XLSX, sheet = sheet, sep.names = " "))
paired <- function(d, cols, src_map) {
  out <- list()
  for (cc in cols) {
    out[[cc]] <- if (cc %in% names(d)) d[[cc]] else rep("", nrow(d))
    s <- src_map[[cc]]
    if (!is.null(s) && s %in% names(d)) out[[paste0(cc, " | source")]] <- d[[s]]
  }
  as.data.frame(out, check.names = FALSE, stringsAsFactors = FALSE)
}
gcols <- tmpl_cols(SHEET_GENERAL); icols <- tmpl_cols(SHEET_INTERVENTION)
gsrc <- setNames(as.list(paste0(gcols, "_source")), gcols)
gsrc[["rationale_climate"]] <- "rationale_climate_source"
isrc <- list(location = "location_source", intervention_stated = "intervention_stated_source",
             rationale_stated = "rationale_source", target_beneficiary = "target_beneficiary_source",
             GESI_intervention = "GESI_source", result_stated = "result_source", result_value = "result_source",
             baseline_value = "baseline_target_source", target_value = "baseline_target_source")
gp <- paired(gen, gcols, gsrc); ip <- paired(int, icols, isrc)

# rows a person has to look at, with the reason
flag <- function(d, rules) {
  why <- rep("", nrow(d))
  for (nm in names(rules)) {
    hit <- rules[[nm]](d); hit[is.na(hit)] <- FALSE
    why[hit] <- ifelse(nzchar(why[hit]), paste(why[hit], nm, sep = "; "), nm)
  }
  why
}
has <- function(d, cn) if (cn %in% names(d)) d[[cn]] else rep("", nrow(d))
g_why <- flag(gen, list(
  "a quote not found on its page" = function(d) Reduce(`|`, lapply(grep("_source$", names(d), value = TRUE), function(s) grepl("NOT FOUND|NOT VERBATIM", d[[s]]))),
  "value outside the list ('other')" = function(d) grepl("'other'", has(d, "extraction_notes")),
  "unclear" = function(d) Reduce(`|`, lapply(c("project_status", "budget_basis", "currency", "GESI_mentioned", "project_lead", "adaptation_framing"), function(c) has(d, c) == "unclear")),
  "year outside 2015-2025" = function(d) grepl("outside the template's 2015-2025", has(d, "extraction_notes")),
  "actor not in the register" = function(d) grepl("not in the register", has(d, "extraction_notes"))))
i_why <- flag(int, list(
  "value not found on its page" = function(d) grepl("NOT FOUND", has(d, "value_check")),
  "metric outside the list ('other')" = function(d) has(d, "result_metric") == "other",
  "result level unclear" = function(d) has(d, "result_level") == "unclear",
  "direction unclear" = function(d) has(d, "result_direction") == "unclear"))

wb <- createWorkbook()
hdr <- createStyle(textDecoration = "bold", fgFill = "#D9E1F2", wrapText = TRUE, valign = "top", border = "bottom")
srch <- createStyle(textDecoration = "italic", fgFill = "#F2F2F2", wrapText = TRUE, valign = "top", border = "bottom")
put <- function(name, df, width = 22) {
  addWorksheet(wb, name)
  writeData(wb, name, df, headerStyle = hdr, withFilter = TRUE)
  sc <- grep(" [|] source$", names(df))
  if (length(sc)) addStyle(wb, name, srch, rows = 1, cols = sc, gridExpand = TRUE)
  setColWidths(wb, name, cols = seq_along(df), widths = ifelse(grepl(" [|] source$", names(df)), 40, width))
  freezePane(wb, name, firstRow = TRUE, firstCol = TRUE)
}
put("project_data_general", gp)
put("project_intervention", ip)
nr <- rbind(
  if (any(nzchar(g_why))) data.frame(sheet = "project_data_general", id = gen$project_code[nzchar(g_why)],
    reason = g_why[nzchar(g_why)], stringsAsFactors = FALSE),
  if (any(nzchar(i_why))) data.frame(sheet = "project_intervention", id = ifelse(nzchar(int$result_id), int$result_id, int$intervention_id)[nzchar(i_why)],
    reason = i_why[nzchar(i_why)], stringsAsFactors = FALSE))
put("needs_review", if (is.null(nr)) data.frame(sheet = character(0), id = character(0), reason = character(0)) else nr, 40)
for (pf in c("proposed_new_actors.csv")) {
  f <- file.path(dirname(GEN), pf); if (file.exists(f)) put("proposed_actors", rd(f), 30)
}
f <- file.path(VOCAB_DIR, "proposed_new_locations.csv")
if (file.exists(f)) { pl <- rd(f); pl <- pl[pl$first_seen_project %in% gen$project_code, , drop = FALSE]; put("proposed_locations", pl, 22) }
about <- data.frame(item = c("set", "general sheet from", "intervention sheet from", "template", "written",
                             "projects", "intervention rows", "results",
                             "how to read", "project codes"),
  value = c(SET, basename(GEN), basename(INT), basename(TEMPLATE_XLSX), format(Sys.time()),
            nrow(gen), nrow(int), sum(nzchar(int$result_id)),
            "Each template column is followed by '<column> | source': the document's own words, the page (PDF page number) and the fact-check verdict in brackets ([verified], [found_other_page], [NOT FOUND]).",
            "Project codes are provisional: they continue after the highest P code in the template's location register and are fixed when the rows enter the master database."),
  stringsAsFactors = FALSE)
put("about", about, 60)
rev_out <- file.path(DEST, paste0(SET, "_review_", stamp, ".xlsx"))
saveWorkbook(wb, rev_out, overwrite = TRUE)
cat("written:\n ", tmpl_out, "\n ", rev_out, "\n",
    nrow(gen), "project(s),", nrow(int), "intervention-sheet row(s),", sum(nzchar(g_why)) + sum(nzchar(i_why)), "row(s) to review\n")
