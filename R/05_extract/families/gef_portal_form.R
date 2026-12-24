# Family module: GEF Portal terminal evaluation and mid-term review form (also
# used for the UNEP operational completion form). 25 portal forms and 8 UNEP
# forms in scope. The portal form is a system-generated PDF of 5 to 19 pages
# with the same sections every time; it summarises a fuller report that the
# 'Annex' section links to. Evidence: Document_Families.docx, sections 3.4-3.5.

MODULE <- list(
  id = "gef_portal_form", label = "GEF Portal TE/MTR form (or UNEP operational completion form)",
  long_doc_pages = 100, keep_pages = NULL,          # always short: whole document

  rf = list(
    # 17 Nov 2026: newer forms list one small table per output ("OUTPUT : 3.3.2
    # ... Total no. of people ... Male Female") over several pages
    patterns = paste0("core indicators|extracted indicators|delivery of outputs|results achieved|",
                      "output ?: ?[0-9]|total no\\.? of|no\\.? of (people|institutions|policies|irrigation)|number of people"),
    prefer = "first",
    annex_start = NULL, extra_pages = NULL,
    # GEF-7 forms: Target at PIF / At CEO Endorsement / Achieved at MTR / Achieved at TE
    anchors = list(
      actual   = "^(achieved|actual|materialized)",
      revised  = "^(at ceo|ceo)",
      target   = "^(target|at pif|pif|expected)",
      baseline = "^(baseline)"),
    vision = TRUE),

  hierarchy = list(outcome = "core indicators", output = "output-level achievements in the findings narrative"),

  notes = list(
    identity = paste(
      "Section I.A 'Description' has rows Project name, Country, GEF ID,",
      "Implementing Agency, Executing Entity, Trust Fund, Project Type,",
      "Objective: copy the title from 'Project name'; project_id is the GEF ID;",
      "resource_id stays empty (the form has no report number). The cover word",
      "'TERMINAL EVALUATION' or 'MID-TERM REVIEW' is document_type_stated and",
      "the header date ('3/14/2025 Page 1 of 10') or the 'TE Submission' row is",
      "the publication date. The lead organisation and publisher is the",
      "Implementing Agency (UNDP, UNEP, FAO, UNIDO ...). Section I.B 'Key",
      "Dates': start_year is 'Implementation Start' (not CEO Endorsement or",
      "Agency Approval); closure_year is 'Actual Completion' (not Expected).",
      "UNEP operational completion form: block 1 'Project Identification' gives",
      "GEF ID, title, executing agency, start date and actual completion date."),
    geography = "Countries are on the cover and in I.A; sites, if any, are in the findings narrative.",
    rationale = paste(
      "The 'Objective' row in I.A or the opening of II.A 'Main findings' states",
      "the objective; the problem it answers is in the same narrative.",
      "Beneficiaries are a core indicator ('Total number of direct",
      "beneficiaries') and II.C 'Gender Equality' gives the gender content."),
    results = paste(
      "Section III 'Core Indicators' is the results table. Older forms list",
      "'EXTRACTED INDICATORS' as label and value rows (Total number of direct",
      "beneficiaries; Ha of land better managed to withstand the effects of",
      "climate change; No. of people trained; No. of institutions with",
      "strengthened capacities; No. of policies, plans and processes ...): each",
      "value is an achieved value. GEF-7 forms list Core Indicators 1 to 11 with",
      "columns Target at PIF / At CEO Endorsement / Achieved at MTR / Achieved",
      "at TE: the result is the 'Achieved' column matching this form (TE or",
      "MTR); PIF and CEO Endorsement figures are targets. Core Indicator 11",
      "(people benefiting, total) anchors the results, then 4 or 3 (area under",
      "improved practices or under restoration), then 6 (emissions mitigated);",
      "when the narrative gives another beneficiary figure the table wins and",
      "the difference goes to result_notes. II.A 'Main findings'",
      "states output-level achievements against targets ('exceeded four of the",
      "seven output level targets'): use it for an outcome-level result when",
      "the indicator set only gives reach. UNEP form: 'Delivery of outputs' and",
      "'Project outcome' are short statements, no targets.",
      "BEYOND THE INDICATOR TABLES (17 Nov 2026): II.A 'Main findings' and the",
      "progress narrative by outcome state results in sentences (people",
      "trained, plans adopted, hectares managed, a headline number of direct",
      "beneficiaries): report each, with qualitative 'yes' when no figure is",
      "given. In the tables, the Male and Female columns are parts of the",
      "total of their row; a breakdown by type of land or of trainee is parts",
      "of the core indicator total. An EMPTY cell is not a zero."),
    finance = paste(
      "I.A or I.C 'Disbursements' gives the GEF grant amount and the cumulative",
      "disbursement; section IV 'Co-financing' lists Sources of Co-financing /",
      "Name of Co-financier / Type / Investment Mobilized / Anticipated at",
      "CEO($) / Materialized at MTR($) / Materialized at TE($). budget_total is",
      "the GEF grant plus the total co-financing ANTICIPATED AT CEO endorsement",
      "(the approved plan); budget_lead_share is the GEF grant; disbursed is",
      "the cumulative disbursement of the grant plus the co-financing",
      "MATERIALIZED (at MTR or at TE). Planned and materialised amounts are",
      "never added together. A mid-term form often prints NO GEF grant amount:",
      "then budget_total is the total co-financing anticipated at CEO, disbursed",
      "is the total materialised, budget_lead_share stays empty, and",
      "finance_notes must begin with 'PARTIAL FIGURES: co-financing only, the",
      "GEF grant is not printed in this form'. Never leave the financing empty",
      "when section IV has figures. budget_year is the year of CEO",
      "Endorsement/Approval. Each co-financier is a funder; type 'Grant' is a",
      "grant, 'In-kind' is other (in-kind contribution), 'Loan' is a loan, and",
      "funding_mechanism_portion is computed from the table. Currency USD. Instrument:",
      "grant. Funder: the Global Environment Facility through the named trust",
      "fund (GEF Trust Fund, LDCF, SCCF) plus each named co-financier. Lead:",
      "the Implementing Agency. Implementer: the Executing Entity.")),

  traps = paste(
    "This form is a summary: expect no components, no sites and no methods.",
    "'Expected MTR' and 'Expected Completion' are plans; only 'Actual' rows are",
    "events. The 'Annex' section holds a link to the full report, nothing more.",
    "A MID-TERM REVIEW form describes a project still running: status_stated is",
    "the mid-term wording, closure_year stays empty (Expected Completion is a",
    "plan), and every result is a mid-term value. The date in the page footer",
    "('7/9/2026 Page 3 of 17') is the print date, not the publication date: use",
    "the 'MTR Submission' or 'TE Submission' row. An empty cell in an indicator",
    "table is not a zero. Places are usually given as counts without names",
    "('41 kebeles across 22 woredas'): give the count of the finest level in",
    "location_count and say in location_notes that they are not named.")
)
