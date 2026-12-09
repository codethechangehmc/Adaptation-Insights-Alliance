# Decisions applied on every rebuild of the ledger

Screening is recomputed from scratch on each run, so every decision a person or a review took is stored here. On 17 Nov 2026 every row of the files below was checked against `04_Screening/scope_screen.csv`: all are applied.

| File | Rows | Content | Origin |
|---|---|---|---|
| `project_start_years.csv` | 592 | Project start year per document, with the evidence line; `start_year_confirmed` holds the year a person or the review confirmed. | **By hand** for `start_year_confirmed`; the rest recreatable: `find_project_start.R` |
| `scope_screen_overrides.csv` | 468 | Every decision that corrects the screener, with who decided and why (includes the screening v2 review of 16 Nov 2026). | **By hand** |
| `scope_reverify_adjudication.csv` | 129 | Rulings from the re-verification round. | **By hand**. `apply_adjudication.R` refuses to start without it |
| `year_overrides.csv` | 44 | Publication years corrected where the document's own date was wrong. | **By hand** |
| `supersedes.csv` | 7 | "This portal sheet is replaced by that full evaluation". | **By hand** |
| `family_census.csv` | 928 | Every document on disk, its page count and project family. | Recreatable: `doc_census.R` |
| `duplicates.csv` | 50 | Which copy of a duplicated document is kept. | Recreatable: `dedup_corpus.R` |
| `adjudication_candidates.csv` | 114 | Documents picked out for a second opinion. | Recreatable: `evidence_scan.R` |
| `scope_screen_reask.csv` | 37 | Documents whose reason was too thin, queued to be judged again. | Recreatable: `screen_rules.R` |
