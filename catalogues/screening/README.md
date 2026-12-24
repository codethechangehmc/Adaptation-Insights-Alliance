# Screening decisions

The screening result is `04_Screening/scope_screen.csv`: one row per document,
final decision in `verdict_ruled`, the rule that set it in `rule_applied`, and
the project start year with its evidence. The readable version of the same
decisions is `03_Documents/Corpus_Inventory.xlsx` (sheet `files`).

This folder holds what `R/03_screen/screen_rules.R` reads to rebuild that
ledger. Running the rebuild again gives the same ledger byte for byte
(checked 17 Nov 2026).

| Folder | Content | In git |
|---|---|---|
| `decisions/` | Decisions applied on every rebuild (see `decisions/README.md`) | yes |
| `logs/` | Append-only logs of what was pulled from or pushed to Zotero | yes |
| `working/` | Snapshots of the ledger taken before large changes; partial screening batches | no (local backup) |

Diagnostic lists written on each run (contradictions, unsure list, portal
sheets and others) are in `07_Pipeline/outputs/screening_reports/`.
