# One-off screening scripts, September and October 2026

Scripts used once for a screening campaign. Their results are stored as
decisions in `catalogues/screening/decisions/` and applied by
`R/03_screen/screen_rules.R`; none of them is needed to rebuild the ledger.

| Script | Campaign |
|---|---|
| `screen_corpus.R` | Folder-label check, September 2026 |
| `repair_scope_screen.R` | Repair of the ledger, 2 Oct 2026 |
| `seed_year_overrides.R` | First seeding of `year_overrides.csv` from GEF dates (still run by `test_screen_prepass.R`) |
| `evidence_scan.R`, `build_adjudication_batches.R`, `apply_adjudication.R` | Recall check of excluded documents and its adjudication (129 rulings) |
| `build_reverify_list.R` | List of documents re-read in the October re-verification |
