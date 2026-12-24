# Reviewed unit table (20 Nov 2026): unit wordings the head-noun rule gets wrong, settled from the gold standard
# (read by Claude) and the review of test run 14b. Rscript build_unit_table.R <repo> <gold interventions.csv> ...
a <- commandArgs(TRUE); REPO <- a[1]; golds <- a[-1]
out_f <- file.path(REPO, "catalogues", "vocabulary", "unit_standard_table.csv")
if (file.exists(out_f)) file.remove(out_f)
source(file.path(REPO, "R", "00_shared", "clean_fields.R"))
.UNIT_TABLE <- character(0)
g <- do.call(rbind, lapply(golds, function(f) { x <- read.csv(f, stringsAsFactors = FALSE, colClasses = "character", encoding = "UTF-8"); x[is.na(x)] <- ""
  x[nzchar(x$result_id) & nzchar(x$result_unit) & nzchar(x$result_unit_standard), c("result_unit", "result_unit_standard", "result_value")] }))
g$u <- tolower(trimws(g$result_unit))
g <- g[!duplicated(g$u), ]
g$rule <- vapply(seq_len(nrow(g)), function(i) unit_standard(g$result_unit[i], g$result_value[i]), character(1))
mis <- g[g$rule != g$result_unit_standard, ]
cat("gold unit wordings:", nrow(g), "| the rule agrees with the gold for", sum(g$rule == g$result_unit_standard), "| table entries from the gold:", nrow(mis), "\n")
tab <- data.frame(unit_as_written = mis$u, unit_standard = mis$result_unit_standard, source = "gold standard (unit as recorded by the reader), 20 Nov 2026", stringsAsFactors = FALSE)
rev <- data.frame(unit_as_written = c("gbv constitutions for women and children", "average food groups", "food groups", "agricultural services",
                                      "disaster risk services", "multi-sector services", "personal capital", "man/month", "men/month"),
                  unit_standard = c("number", "number", "number", "number", "number", "number", "number", "person-months", "person-months"),
                  source = "review of test run 14b against the documents, 20 Nov 2026", stringsAsFactors = FALSE)
tab <- rbind(tab, rev[!rev$unit_as_written %in% tab$unit_as_written, ])
write.csv(tab, out_f, row.names = FALSE, fileEncoding = "UTF-8")
print(tab[, 1:2], row.names = FALSE)
