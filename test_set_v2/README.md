# Test set v2 and the results of test run 18

The test set used for the 11 November 2026 template: 12 projects, 13 documents, all in scope under the current screening (project started in 2015 or later). Each document has a reference extraction in the new template, made by reading the whole document, with a quote and page for every value. The reference extractions are kept by the team to score extraction methods and are not in this repository.

## Files

| File | Content |
|---|---|
| `documents.csv` | The 13 documents: code, set, funder, project, file name, document type, project start year. G2-01 is one project with two documents (mid-term and final evaluation). |
| `run18_results_development_8_projects.xlsx` | Output of the pipeline for the 8 development projects (G2-01 to G2-08). |
| `run18_results_unseen_4_projects.xlsx` | Output of the pipeline for the 4 unseen projects (G2-11 to G2-14). |

The sets:
- **development:** 8 projects drawn at random on 17 November 2026. The pipeline was developed on them.
- **unseen:** 4 projects drawn at random on 18 November 2026, one per funder. They were used to review two runs (16 and 17) on 20 November 2026, so they are no longer a clean holdout for this pipeline.

## The result workbooks

Test run 18 was run on 20 November 2026 with gpt-5-mini, and gpt-5 for the reading step. Its answers were coded again on 24 and 25 November 2026 with the coding in this branch (places, page citations, quotes only).

Layout:
- the template columns of 11 November 2026, in their order;
- after each column that has evidence, a column `<column> | source` with the document's words, the page and the result of the check in brackets;
- after the last template column: the links between results (`relation`, `part_of_result`), the standard unit, a `reviewer comment` column and the test label;
- extra sheets: `codes of this run`, `proposed new locations`, `proposed new actors`, `about this file`.

Pages are cited as `printed p. 54, PDF p. 59` when the page prints its number, and as `PDF p. 59` otherwise.

Scores of run 18 against the reference extractions:

| Measure | Development (8 projects) | Unseen (4 projects) |
|---|---|---|
| Reference results found | 220 of 253 (87%) | 97 of 117 (83%) |

## The code

The code of run 18 is in `R/` on this branch. The steps, run in this order on a manifest CSV with the columns `project_code,pdf,focus`:

```
EXTRACT_OUT_DIR=<run> Rscript R/05_extract/extract_verbatim.R <manifest.csv>        # general sheet and results tables
EXTRACT_OUT_DIR=<run> Rscript R/05_extract/extract_narrative.R <manifest.csv>       # text read passage by passage
EXTRACT_OUT_DIR=<run>/interventions Rscript R/05_extract/extract_interventions.R <manifest.csv>   # interventions and places
EXTRACT_OUT_DIR=<run> Rscript R/06_harmonise/harmonize.R                            # coding of the general sheet
CONSOLIDATE=0 EXTRACT_OUT_DIR=<run> INT_OUT_DIR=<run>/interventions Rscript R/06_harmonise/harmonize_interventions.R   # coding and checks of the results
```

- All prompts are in `R/00_shared/prompts_extraction.R`.
- The checks applied in code are in `R/00_shared/result_checks.R`, `quote_gate.R`, `page_locator.R`, `place_rules.R` and `rationale_rules.R`.
- `R/00_shared/paths.R` expects the team's folder layout: the template, the vocabulary and the documents sit outside the repository. The copies of the template and the vocabulary are in `template/`.

Changes since run 18:
- The model is gpt-6.1-terra in every step, with reasoning effort medium set in every call (9 December 2026). OpenAI shuts down gpt-5-mini and gpt-5 on 11 December 2026. The new model is being measured on the 12 projects against run 18.
- Two prompt edits were written after run 18 and have not been run yet: places (s1-v4.6, int-v2.5) and quotes copied word for word (s1-v4.7, int-v2.6).
- The code was rebuilt on 9 December 2026 from a recovered copy. The offline tests pass: 263 regression cases, 72 result checks, 26 unit cases, 52 place cases and 12 number readings.
