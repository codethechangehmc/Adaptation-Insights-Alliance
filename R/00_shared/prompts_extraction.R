##############################################################################
# prompts_extraction.R - the instructions and the answer forms of the three
# extraction passes, in one place (20 Nov 2026).
#
#   main pass (extract_verbatim.R)        s1_system(), s1_user(), s1_groups()
#   reading step (extract_narrative.R)    nar_system(), nar_user()
#   intervention pass (extract_interventions.R)  int_system(), int_user(), int_groups()
#
# How the prompts are built, and why (sources: OpenAI GPT-5 prompting guide,
# OpenAI prompt engineering and reasoning best practices, Anthropic prompting
# best practices, ellmer prompt-design and structured-data articles):
#   * The system prompt is the same for every call on one document (role,
#     rules of evidence, the family's traps). The user turn puts the document
#     first and the task last. The shared opening (system prompt + document)
#     lets OpenAI cache the document after the first of the six calls, and a
#     task placed after a long document is answered better.
#   * Markdown headings for the rules, XML tags around the document and the
#     task, so the model can tell the document from the instructions.
#   * Plain sentences that say what to do and why. No capitals for emphasis:
#     GPT-5 follows instructions literally, and insistent wording makes it
#     over-apply a rule.
#   * No contradictions: GPT-5 spends its reasoning reconciling them. Each rule
#     is stated once, in the task; a field description says only how to write
#     that field.
#   * An empty field is always allowed ("leave it empty when the document does
#     not state it"): without that exit a model fills fields with guesses.
# The fields of the forms are those of the earlier prompts (s1-v3.9, nar-v2.4,
# int-v1.7), so the code that reads the answers is unchanged. The form of the
# reading step (ANSWER) stays in extract_narrative.R.
# Placeholders {{like_this}} are filled by ellmer::interpolate().
##############################################################################

PROMPTS_VERSION <- "prompts-2026-11-20"

pg <- function() ellmer::type_array(items = ellmer::type_integer(),
  description = "Page numbers ([page N]) where this information was found.")
pg1 <- function(what) ellmer::type_integer(paste0("Page number ([page N]) of ", what,
  ". One page. 0 when the field is empty."))

# ----------------------------------------------------------- shared rules ----
P_EVIDENCE <- r"---(
# Rules of evidence
1. Take every value from this document. When the document does not state something, leave the field empty (an empty string, or an empty list). An empty field is a correct answer; a value from general knowledge, from another project or from a guess is an error, because the dataset is used for decisions.
2. Copy quotes word for word, numbers and punctuation included: a program looks for each quote on the page.
3. Give the page of every value. Pages are marked [page N] in the document.
4. Where a field asks for the document's words, use them. Where it asks for a choice from a list, pick the option that fits.
5. Report what the project actually did or achieved. Planned and target values go only in the fields made for them.
6. Numbers about the evaluation itself (sample size, people interviewed, focus groups) describe the study, not the project.
7. When a table covers several projects, read only this project's row.

# Names of organisations
Write a national body (ministry, department, directorate, agency, authority, government, national institute or fund) with the country of the project after a comma, as the actor register does: "Ministry of Agriculture and Food Security, Malawi", "Government of Mozambique". An international organisation keeps its name alone.
)---"

.s <- function(x) if (is.null(x) || !length(x) || is.na(x[1])) "" else as.character(x[1])
# the family section of a system prompt: the document family and its traps
.fam <- function(label, traps) if (nzchar(.s(label))) paste0("# This document family: ", .s(label), "\n", .s(traps)) else ""

s1_system <- function(family_label = "", family_traps = "") {
  as.character(ellmer::interpolate(r"---(
You read the completion report or evaluation of one climate adaptation project in African agriculture, and you fill in a form with what the document states about the project. Each call asks for one part of the form.
{{evidence}}
# When sources disagree
When two tables or passages disagree, the identification block (data sheet, basic data page, project information table) wins, and the disagreement is mentioned in the notes field of the form.

{{family}}
)---", evidence = P_EVIDENCE, family = .fam(family_label, family_traps)))
}

# The user turn: the document first, then any material read in code (the
# results table read as a table, the note on attached page images), then the
# task. The document opens the turn so that the six calls on one document share
# the same opening and OpenAI caches it.
s1_user <- function(doc_text, group, focus = "", family_note = "", context = "") {
  as.character(ellmer::interpolate(r"---(
<document>
{{doc}}
</document>
{{context}}
<task part="{{group}}">
{{focus}}{{task}}{{note}}
</task>
)---", doc = doc_text, group = group, context = .ctx(context),
    focus = if (nzchar(.s(focus))) paste0("This document covers several programmes. Answer only for ", focus, ": leave out the rows, results and financing of the others.\n\n") else "",
    task = trimws(S1_TASKS[[group]]),
    note = if (nzchar(.s(family_note))) paste0("\n\n## In this document family\n", family_note) else ""))
}

# ------------------------------------- material handed over by the code ----
.ctx <- function(x) { x <- x[nzchar(x)]; if (length(x)) paste0("\n", paste(x, collapse = "\n\n"), "\n") else "" }

# the results table read as a table by rf_table.R, with its columns named
ctx_table <- function(tbl, names_may_shift = FALSE) {
  if (!length(tbl)) return("")
  paste0("<indicator_table rows=\"", length(tbl), "\">\n",
    "These rows were read from the results table as a table, so each figure carries the name of its column. ",
    if (names_may_shift) paste("The figures of a row belong together. The indicator name was rebuilt from wrapped lines and may belong to the row above or below:",
                               "check each name against the page text or image, and leave out a row whose name you cannot confirm.")
    else "For these rows they are more reliable than the page text, which loses which figure is in which column.",
    "\nThe value marked ACTUAL ACHIEVED is the result. The BASELINE and TARGET of the same row go in the baseline and target fields of that result. An ACTUAL ACHIEVED of 0 is a result, with status not achieved.\n\n",
    paste(tbl, collapse = "\n"), "\n</indicator_table>")
}

# the note that goes with page images attached to the call
ctx_images <- function(pages) {
  if (!length(pages)) return("")
  paste0("<attached_images pages=\"", paste(pages, collapse = ", "), "\">\n",
    "The results-table pages are attached as images, because a table loses its columns in the text layer. ",
    "Where the text of these pages is unclear, read the values from the images.\n</attached_images>")
}

# the places found by the locations call, handed to the interventions call
ctx_locations <- function(names, countries) {
  if (!length(names)) return("")
  paste0("<locations_already_identified count=\"", length(names), "\">\n",
    paste0("- ", names, ifelse(nzchar(countries), paste0(" [", countries, "]"), ""), collapse = "\n"),
    "\n</locations_already_identified>")
}

# the results of the main pass, handed to the interventions call
ctx_results <- function(lines) {
  if (!length(lines)) return("")
  paste0("<results_already_extracted count=\"", length(lines), "\">\n",
    paste(lines, collapse = "\n"), "\n</results_already_extracted>")
}

# ------------------------------------------------------- main pass tasks ----
S1_TASKS <- list(

identity = r"---(
## Goal
Identify the project and its timeline: its title and identifiers, the organisation that leads it, its dates, its status at the time of the document, and how the document describes itself.

## Where to look
The cover and the identification block that the family note names (data sheet, basic data, project information table, key dates).

## Rules
- The project title is the project's name, not the report's ("Evaluation Report" is a report title). Write it in sentence case even when the cover prints it in capitals, keep abbreviations as printed, and leave out project and document codes.
- The start is the date the project actually started: effectiveness, entry into force, signature or official launch. Use the approval date only when the document gives no later start date. Concept, design and endorsement dates are not starts, and neither is the approval of an extension. When no date is given but the document states an implementation period ("implemented between 2017 and 2022") or says since when the project runs ("under implementation since 2018"), use that first year.
- The closing year is the actual closing. For a project still under way (interim and mid-term evaluations, progress reports), leave it empty: a planned or revised closing date is not a closing.
- The lead is the organisation accountable for the project (often the implementing agency or the publisher; the family note names the role), never one of its departments or units. An organisation that both commissions and delivers the work is the lead and also an implementor.
- The publication date is the document's own date (cover, date of report, submission date), never the version date of a template or form printed in a header or footer.
)---",

geography = r"---(
## Goal
Say where the project worked: the African countries where it implemented activities, the document's own statement of its scope, and the number of places with the passage that gives or lists them.

## Rules
- Read the whole document and put together the lists of places that appear in different sections.
- The number of places counts the distinct places in Africa where the project implemented interventions, at the finest level the document counts or lists for the whole project ("40 villages" gives 40; "12 districts in 3 countries" gives 12; a project whose places are only countries gives the number of countries). Count each place once.
- When the document gives the number only approximately ("about 40 villages"), write 40 and put the qualifying word in its own field.
- Places outside Africa are not counted; name them in the location notes with their number.
- A country named only as part of a wider programme, region or series in which this project did no work is not a country of this project. A report on the Djibouti project of a programme that "starts with Djibouti and Kenya" gives Djibouti; the identification block (Country: ...) says which country the project is in.
- Places that appear only as context, comparison, mission destinations, event venues or partner headquarters are not places of the project. The evaluation's own fieldwork (focus groups, interviews, survey rounds) is not a place.
- When the document gives several numbers of places at one level for different activities, give the number for the whole project ("41 kebeles" across the project, not the "32 kebeles" of one activity). A number of plans, studies or committees is not a number of places ("15 watershed management plans"). A number stated once in passing ("shared with all communities across the 21 sites") or inside a result sentence ("across most of the 14 districts") is still the document's number.
- Places that are only the subject of a study, plan or proposal of the project are not places where it worked.
- When the document never gives a number of places and never lists them, leave the count empty.
- The location notes are quotes, each followed by its page. The code writes the count and its explanation in front of them.
)---",

rationale = r"---(
## Goal
Answer four questions about the project, each with a quote from the document, then say who it benefits:
1. What did the project set out to do? (its objective)
2. What climatic problem made it necessary?
3. What non-climatic problem made it necessary?
4. Why, in the document's own words, was the project needed?

## Where to look
The section that describes the situation when the project was designed, near the beginning: "Context at appraisal" (World Bank), "Relevance of project design" or "Relevance of project development objective" (AfDB), "Project context", "Background" or "Problems the project was developed to address" (GCF and evaluations), "Project overview" (Adaptation Fund), "Main findings" (GEF forms). The family note names it for this document. The problem is sometimes stated again later; the first statement is usually the clearest.

## 1. Objective
The sentence printed as the project's objective, under any label (project development objective, development objective, objective, overall or overarching objective, goal, objectif global), copied as printed, even when the same sentence also says why the project was needed.

## 2 and 3. Climatic and non-climatic problems
- A passage that describes the situation before the project: what was wrong or at risk.
- Climatic: drought, erratic rainfall, floods, heat, storms, sea-level rise, climate-driven pests or diseases, or exposure to them ("Djibouti is extremely vulnerable to climate variability"); or the climate-related benefit the project sought (water security under variable rainfall).
- Non-climatic: poverty, food insecurity, land degradation, weak markets, insecure tenure, weak institutions or services, conflict, gender gaps.
- Not a problem of this kind: what the project did or achieved; difficulties met during implementation (delays, COVID-19, procurement).
- Test: read the quote on its own. It describes what was wrong or at risk before the project. A sentence about what the project did, built, achieved or aimed at fails the test, and so does a list item of outputs.
- Short documents (GEF portal forms, completion summaries) often state no problem. Leave the field empty then: an empty field is the correct answer, a passage that fails the test is an error.
- When the problem is described in two places, quote both, joined by " ... ". Up to 100 words each.

## 4. Why the project was needed
- The passage where the document connects the problem to the project: the project was designed to, responds to, aims to address, was needed because. The best passage links the climatic and non-climatic problems ("droughts combined with human activities are gradually fuelling desertification ... RLACC was designed to strengthen the resilience of vulnerable communities, particularly nomads and agro-pastoralists").
- Test: read the quote on its own. It names a problem and says the project answers it.
- These do not answer the question: the objective sentence; alignment with national or funder strategies; the history of earlier programmes; a relevance rating; a description of the project's approach or components; lessons or recommendations. When no passage passes the test, leave the field empty.
- Use a passage not already quoted for questions 2 and 3.

## Who benefits
- Ministries, agencies, project teams and researchers are the channel, not the beneficiary. Quote the passage that shows who the project ultimately benefits: reached, trained, supported, served, targeted, received or counted as beneficiaries. A group only mentioned in the document is not a beneficiary group.
- List every beneficiary group the document names as targeted or as receiving support, each with its own quote, in the document's words ("farmers" stays "farmers"; "smallholder farmers" only when the document says smallholder or small-scale). Look beyond the objective: the component and results sections name groups too. When the document speaks only of the population or of beneficiaries without naming a group, give one entry "no group named" with that sentence.
)---",

gesi = r"---(
## Goal
Answer three questions about gender equality and social inclusion (GESI), with quotes:
1. Which social groups did the project target, or report on, from an inclusion perspective?
2. What did the project do for these groups?
3. In the document's own words: which passages say what the project did on gender and inclusion, for whom, and with what results?

## Where to look
GESI information is spread over the document, in four places. Read all four:
- the objective and the project description or relevance section: the groups the project set out to reach;
- the results table and the beneficiaries table: targets and results by sex or age ("Female beneficiaries (percentage)", "40% of beneficiaries women", "% of women");
- the gender section, when there is one: "Gender" under "Other outcomes and impacts" (World Bank), "Assessment on the performance of gender equality" (AfDB), "Gender Equality" (GEF forms), the gender chapter of an evaluation;
- the safeguards section: indigenous peoples, vulnerable and marginalised groups.

## 1. Groups
- A group the document singles out for inclusion: women, youth, widows, female-headed households, people with disabilities, indigenous peoples, pastoralists, landless farmers, migrants or displaced people, people living with HIV, people in remote or conflict-affected areas.
- Test: the quote names the group and says the project targeted, prioritised or reached it, or gives a target or a result for it ("35% of beneficiaries were women").
- Not a group: farmers or communities who are simply the project's beneficiaries; an occupation or a category of beneficiary (agro-breeders, small-scale farmers, entrepreneurs, pupils, teachers, cooperatives) unless the document singles it out as disadvantaged; a group named only to describe the context ("women and children are burdened by domestic work").
- Each group once, under the document's word.
- Use the document's word: young people are youth, not children.

## 2. Measures
- A measure the document says was done: a gender analysis, strategy or action plan; a quota or target for a group; indicators or data by sex or age; a gender specialist or budget; women-only groups or targeted mobilisation; training adapted to a group; credit, inputs or assets for a group; land or water rights; places for women or youth in committees and decisions; household dialogue or work on norms; jobs or enterprises for a group; time-saving measures or childcare; local or indigenous knowledge; inclusive policies; results reported for a group.
- Test: the quote says what was done and for whom. A plan to do it, a recommendation, or general wording ("gender was mainstreamed", "gender was considered", "balanced representation") is not a measure.
- One entry per measure, each with its own quote.

## 3. Passages
Copy the passages that say it, word for word, joined by ' ... ': the groups and measures above, the figures the document gives for specific groups, and any definition it uses (the age range of youth). Do not write a summary in your own words: a program checks every passage against the page text. When the document says nothing on gender or inclusion, write: The document does not address gender equality or social inclusion.
)---",

results = r"---(
## Goal
List every achieved result of this project that the document reports with a number, one entry per reported figure, each with the quote that prints it.

## What counts as a result
A quantity the project delivered or changed: people reached, trained or served; households; jobs; hectares restored, irrigated or under improved management; production, yields, incomes and prices of beneficiaries; infrastructure and assets built (km of road, wells, markets, storage); animals; groups formed or strengthened; emissions avoided; policies or plans adopted; and adoption or achievement percentages of such quantities.
Shortfalls are results too: an indicator that fell short or delivered nothing is an entry with its actual figure ("0 of 2 collection centres built": value 0, status not achieved; "10 of 17 warehouses": value 10, status partially achieved).

## What is not a result
Leave these out; they are not achievements of this project:
- targets, baselines, plans and appraisal figures (a baseline or target goes in the baseline and target fields of the achieved entry);
- an achievement stated without a number (the dataset records only results with a number);
- durations, dates, and counts of reports, meetings, missions, recommendations or contracts; applications or applicants to a call (the selection is a step, what was funded or delivered is the result); staffing; budgets, costs, disbursements and other money, except the income, prices, revenue or savings of beneficiaries;
- ratings and scores ("moderately satisfactory"), percentages of a target achieved ("% realised", "progress towards target") and completion rates ("95% physical implementation", "14 of 15 outputs achieved");
- figures of the economic analysis (net present value, rate of return, carbon over 20 years, cost per beneficiary) and statistics about the country or the area;
- figures of a predecessor programme, of another project, or of an operation of another funder or programme that the document reports (an activation financed by another donor); works the document attributes to partners outside the project ("leverage effect", replication by others);
- a count of places that only says where the project worked ("20 pilot villages"); a count of places counts only when something was achieved there ("villages where tenure was clarified");
- the lines of a long list in an annex printed under a total or sub-total (the members of each of 25 cooperatives): only the total and the sub-totals are entries;
- figures of the project's own management: implementation of the work plan or of the monitoring and evaluation plan, reports produced, staff recruited, disbursement or physical implementation rates.

## Test for each entry
Before you write an entry, check all four:
1. The number is printed in the quote you give.
2. It is something achieved: not a target, a plan, a capacity or the situation before the project.
3. This project achieved it, with its own money.
4. The metric says what is counted, so that a reader understands it without the document.
An entry that fails one of these is left out.

## Where to look
Start with the results table: the family note says where it is and what its columns are called, and when an indicator table read in code is given above, its rows say which figure is in which column. Then read the achievement or efficacy narrative, the impact chapter, the boxes and the annexes that analyse results (efficiency text, the borrower's or implementer's report, impact evaluation findings). The most important results are often outside the table, and completion figures per output are usually stated in the narrative.

## How entries relate
- One entry per reported figure. A figure quoted again elsewhere (a summary repeating the table) is not a new entry.
- A total and its parts: the total is an entry, and each part is its own entry with relation "part of" and part_of set to the metric_stated of the total, copied exactly ("545 people trained: 75 PhD, 97 MSc, 374 short courses"; "663,200 beneficiaries, 55% women").
- The same achievement measured another way (49 khettaras over 8,800 m) is "other measure of" the first. When one figure counts the people or households reached and another the sessions, works or area that reached them, the people are the result and the other figure is its "other measure of".
- When the document gives two different values for the same result, the table's value is the entry and the other value is a second entry with relation "conflicting figure for".
- Different things (the yield of sorghum and the yield of millet) are separate entries with relation empty. Do not compute a total the document does not print.

## Always include
The project's total number of direct beneficiaries (people; or households or farmers when people are not counted), wherever it is printed: a direct-beneficiaries indicator, an objective-level row, a beneficiaries table, a key-outputs box or the narrative. Country shares, components and sub-groups are separate entries with project_total "no".
People reached by one activity (trained, reached by awareness raising, receiving inputs) are results of their own, with a metric that says so ("people reached by awareness raising through NGOs"), even when the document calls them beneficiaries. They are the project's total of beneficiaries only when the document presents them as such.

## Special cases
- When a table cell holds an index or a percentage and the narrative beside it gives the real count ("409,089 people and 1,352,522 livestock"), report the count.
- In a mid-term review, report the latest progress values and write "mid-term value" in scope.
- Write the metric and the unit in the document's words; the classification into the template's lists is done later. The metric names what is counted and what happened to it ("households benefiting from social transfers", "farmers trained"), never a clause of figures ("going from 30% to 98%").
)---",

finance = r"---(
## Goal
Give the project's financing: the planned total, the amount spent, the currency, the approval year, the financing instruments, the funders and the implementing agencies.

## Where to look
The title page and the financing table of the identification block first; the family note says where it is and in which currency.

## Rules
- The planned total is the total of the financing plan across all sources (the lead fund's grant or credit, co-financing, government counterpart, beneficiaries' contribution). The amount spent is a different field: actual disbursement or expenditure, summed over the sources when several are given.
- Write amounts as plain digits in full units (UA 1.71 million gives 1710000), and copy the printed form ("UA 1.71 million") in the matching "_stated" field so the figure can be found on the page.
- The approval year is the year the project or its financing was approved: Board approval, CEO endorsement or approval, approval date in the data sheet, date approved.
- The financing instrument is what the title page or the financing table calls the money: "SMALL GRANT", "IDA credit", "GEF grant". The World Bank's "Investment Project Financing" is a category of operation, not an instrument: when it is printed in the data sheet, look on the title page for the instrument.
- The funding mechanism lists the instrument types (grant, loan, investment, other), not the names of funds or accounts, with their shares computed from the printed amounts: "grant (40%) + loan (40%) + other-in-kind contribution (20%)". A project financed by grants only is "grant (100%)".
- Funders are the organisations whose money is in this project's financing table or budget, including named trust funds and co-financiers. A fund mentioned for a related, parallel or follow-up activity is not a funder. For a line that names an instrument ("IDA credit"), give the organisation behind it. Account numbers ("TF-B4002") and generic row labels ("Borrower/Recipient", "Local Beneficiaries", "CONTREPARTIE") are not organisations: when a financing table shows only account numbers, give the trust funds the text names for them. A GEF trust-fund code (GET, LDCF, SCCF) means the Global Environment Facility. A named government ("Government of Benin") is a funder.
- Implementors are the agencies that carried out the project: those designated in the identification block and the co-implementing national agencies named in the text, including a delivery partner that carried out activities. The borrower or recipient that signs for the financing (often a ministry of finance) is not an implementor unless the document says it carried out activities. An agency that was trained, supported, consulted or sat on a committee is not an implementor. The agency that supervises for the funder (the World Bank, a GEF agency, an Adaptation Fund implementing entity) is the lead, not an implementor, unless the document says it executed activities itself.
- Mention in the finance notes any contradiction between financing tables or counterpart funding that never came.
)---"
)

# ------------------------------------------------------- main pass forms ----
s1_groups <- function() {
  T <- ellmer::type_string; E <- ellmer::type_enum; A <- ellmer::type_array; O <- ellmer::type_object; I <- ellmer::type_integer
  NATIONAL <- "A national body is written with its country (rules of the system prompt)."
  list(
  identity = list(task = S1_TASKS$identity, type = O(
    project_title = T("The project's name, as printed in the identification block or on the cover, in sentence case, abbreviations kept, without project or document codes. Copy the other characters exactly, spacing around hyphens and slashes included."),
    project_id = T("The publisher's project identifier as printed in this document, in the form the family note gives. Empty when none is printed."),
    project_lead_name = T(paste("Name of the organisation that leads the project, as the document names it.", NATIONAL)),
    publication_year = T("Year of the document's own date. Empty when the document carries no date of its own."),
    publication_date_stated = T("The document's own date exactly as printed ('10/01/2023', 'May 31, 2024'). Empty when only a year is printed."),
    start_year = T("Year the project actually started (see the rules of the task). Four digits."),
    start_year_quote = T("Short exact quote with the start date ('Effectiveness date: 12 March 2017'). Empty when the start comes from an implementation period only."),
    start_year_page = pg1("the start quote"),
    closure_year = T("Year the project actually closed. Empty when it is still under way or the closing is not stated."),
    closure_year_quote = T("Short exact quote with the closing."),
    closure_year_page = pg1("the closing quote"),
    implementation_period = T("The implementation period as the document states it ('2017-2022'). Empty when none is stated."),
    document_type_stated = T("The document's own designation of itself, word for word ('Implementation Completion and Results Report')."),
    status_stated = T("Short exact quote saying whether the project has closed or is still under way at the time of the document. Empty when the document does not say."),
    status_page = pg1("the status quote"),
    resource_id = T("The document's own report or document number as printed, in the form the family note gives. Grant, loan and trust-fund account numbers, routing codes and date codes are not document numbers. Empty when none is printed."),
    project_title_page = pg1("the project title"),
    project_id_page = pg1("the project identifier"),
    project_lead_page = pg1("the naming of the lead organisation"),
    publication_year_page = pg1("the document's own date"),
    implementation_period_page = pg1("the implementation period"),
    document_type_page = pg1("the document's designation of itself"),
    resource_id_page = pg1("the document number"),
    source_pages = pg())),

  geography = list(task = S1_TASKS$geography, type = O(
    scope_stated = T("Exact quote of the document's own statement of its geographic scope ('The project covered 24 counties')."),
    location_count = T("The number of places as digits only (see the rules of the task). Empty when the document neither gives nor lists places."),
    location_count_basis = T("One sentence naming the places counted, their level (villages, districts, countries) and the pages of the list or number, so the count can be checked."),
    countries_stated = A(items = T(), description = "Names of the African countries where this project implemented activities, one per entry, as the document names them. Not the other countries of a wider programme. Empty list when none is named."),
    location_count_qualifier = T("The qualifying word printed with an approximate number of places ('about', 'over', 'more than'). Empty when the number is exact."),
    location_notes = T("Quotes from the document that name where the project worked, each followed by its page ('... [page 5]'): the passage that gives or lists the places, any number of places it states, and places outside Africa with their number. Quotes only, no commentary."),
    scope_page = pg1("the scope statement"),
    location_notes_page = pg1("the passage quoted in the location notes"),
    source_pages = pg())),

  rationale = list(task = S1_TASKS$rationale, type = O(
    rationale_climate = T("Answer to question 2: the climatic problem, quoted (passages joined by ' ... '), up to 100 words. Empty when the document names none."),
    rationale_climate_page = pg1("the climatic passage"),
    rationale_nonclimate = T("Answer to question 3: the non-climatic problem, quoted (passages joined by ' ... '), up to 100 words. Empty when the document names none."),
    rationale_nonclimate_page = pg1("the non-climatic passage"),
    rationale_project = T("Answer to question 4: the passage that connects the problem to the project, quoted, up to 100 words. Empty when no passage passes the test of question 4."),
    rationale_project_page = I("Page of the project rationale."),
    objective_stated = T("Answer to question 1: the objective exactly as printed, one statement. Empty only when the document prints no objective."),
    objective_page = pg1("the objective"),
    target_beneficiary_stated = T("Exact quote showing who the project ultimately benefits. Empty when no passage shows it."),
    target_beneficiary_page = I("Page of that quote."),
    target_groups_stated = A(description = "Every beneficiary group the document names, one entry per group with its own quote; one entry 'no group named' when the document names none. Empty list when the document says nothing about who benefits.",
      items = O(group = T("The group in the document's words, or 'no group named'."),
                quote = T("Short exact quote showing the group is targeted or reached."),
                page = I("Page of the quote."))),
    source_pages = pg())),

  gesi = list(task = S1_TASKS$gesi, type = O(
    GESI_groups_stated = A(description = "Answer to question 1: one entry per group that passes the test. Empty list when none.",
      items = O(group = T("The group as the document names it."),
                quote = T("Short exact quote that names the group and shows it targeted, reached or reported on."),
                page = I("Page of the quote."))),
    GESI_approaches_stated = A(description = "Answer to question 2: one entry per measure that passes the test. Empty list when none.",
      items = O(approach = T("The measure in the document's words, short."),
                quote = T("Short exact quote saying what was done and for whom."),
                page = I("Page of the quote."))),
    GESI_project = T("Answer to question 3: the document's own passages, copied word for word (passages joined by ' ... '), up to 100 words. Never a summary in your words. When the document says nothing on the subject, write: The document does not address gender equality or social inclusion."),
    GESI_project_quote = T("Short exact quote from the document's gender or inclusion text. Empty when there is none."),
    GESI_project_page = pg1("that quote"),
    source_pages = pg())),

  results = list(task = S1_TASKS$results, type = O(
    results = A(description = "One entry per reported figure of an achieved result.",
      items = O(
        value = T("The number as digits, with the decimals the document gives: 14325 for '14,325'; 4700000 for '4.7 million'; 47 for '47 percent'; 3.6 stays 3.6. No separators, units, qualifiers or ranges."),
        metric_stated = T("What is counted and what happened to it, in the document's words (the indicator name, or 'farmers trained'). Never a clause of figures."),
        statement = T("One sentence a reader understands without the document: what was achieved or counted, the value with its unit, for whom or where, and when, in the document's words. For a table row, name the indicator and say whether the value is the end-of-project, mid-term or a dated value, with the target when the row gives it ('Farmers adopting climate-smart practices: 73,052 at completion, against a target of 59,103'). A sentence of its own, never a copied table row and never a pointer word ('these', 'of which')."),
        unit_stated = T("What the value counts, in the document's words ('farmers', 'ha', 'households'). For a percentage, % followed by what it is a percentage of ('% of households'). Empty when none is stated."),
        indicator_level = E(values = c("outcome", "output", "narrative"), description = "outcome = an indicator at the level of the project's objective (development objective, outcome or core indicators); output = a component, output or intermediate indicator; narrative = a figure in running text only. The family note gives the names this document uses."),
        status = E(values = c("achieved", "partially achieved", "not achieved", "no target stated"), description = "Achievement against the target, as the document rates it."),
        value_type = E(values = c("achieved", "target", "baseline", "planned", "estimate", "context"), description = "What kind of figure the value is. Every entry should be achieved, because only achieved values are results. When a figure turns out to be a target, a baseline, a plan, an estimate or a statistic about the country or area, mark it so: such entries are removed."),
        category = E(values = c("reach_people", "physical_quantity", "effect_rate", "institutional", "other"), description = "reach_people = people, households, farmers, jobs or trainees; physical_quantity = land, water, production, animals, length or structures; effect_rate = a percentage, rate, yield, income or other measure of change; institutional = plans, policies, agreements, committees, systems, events, products; other = anything else."),
        project_total = E(values = c("yes", "no", "unknown"), description = "yes = the whole-project total; no = a country share, a component, a site or a sub-group; unknown = the document does not say."),
        in_summary = E(values = c("yes", "no"), description = "yes = the figure is also quoted in the executive summary, the achievement narrative or the justification of a rating; no = only in a table or annex."),
        scope = T("Coverage in one short phrase: component, place, whole programme or one country; 'mid-term value' in a mid-term review."),
        page = I("Page where the value is printed."),
        result_quote = T("The row or sentence that prints this result, copied exactly (up to 40 words). It contains the value as printed: for a table row, the label with its cells."),
        value_qualifier = T("The qualifying word printed with the figure ('about', 'over', 'more than', 'nearly', 'approximately', 'estimated', 'environ'). Empty when the figure is exact."),
        baseline = T("The baseline of the same indicator, as digits, when the document prints it as the baseline. Empty otherwise."),
        target = T("The target of the same indicator (end or revised target), as digits, when the document prints it as the target. Empty otherwise."),
        year = T("Year the value was measured or reported, as printed beside it ('Dec 2021' gives 2021). Empty when none is given for this figure."),
        disaggregated = T("Values of this same result for specific groups as 'group: value' pairs joined by '; ', groups named as in the document ('women: 6400; youth: 2100'). Empty when none."),
        methodology_stated = T("How the result was measured, copied word for word from the document (survey, monitoring data, field visits), short. Empty when not stated."),
        evidence_source_stated = T("The data or documents the figure comes from, as named (M&E database, progress reports, endline survey). Empty when not stated."),
        relation = E(values = c("", "part of", "other measure of", "conflicting figure for"), description = "Empty for a result that stands on its own; otherwise the relation described in the task."),
        part_of = T("When relation is not empty: the metric_stated of the entry it belongs to, copied exactly. Empty otherwise."),
        component = T("The component, output or line of work this indicator belongs to, in the document's words. Empty for a project-wide indicator or when the document does not say.")
      )),
    result_notes = T("Caveats that change how the numbers read (double counting, data quality, contradictions) and notable failed indicators, briefly. Empty when none."),
    source_pages = pg())),

  finance = list(task = S1_TASKS$finance, type = O(
    budget_total = T("The planned total across all sources, as plain digits in full units (33000000; never '33,000,000', '33 million' or 3.3e+07)."),
    budget_lead_share = T("The lead funder's envelope alone, as plain digits in full units. Empty when it equals the total."),
    disbursed = T("The amount actually spent or disbursed, summed over the sources, as plain digits in full units. Empty when not stated."),
    budget_total_stated = T("The total exactly as printed ('UA 1.71 million', 'US$ 33,000,000'). Empty when budget_total is empty."),
    budget_lead_share_stated = T("The lead funder's envelope exactly as printed. Empty when budget_lead_share is empty."),
    disbursed_stated = T("The amount spent exactly as printed. Empty when disbursed is empty."),
    budget_total_page = pg1("the total"),
    budget_lead_share_page = pg1("the lead funder's envelope"),
    disbursed_page = pg1("the amount spent"),
    currency_page = pg1("the currency"),
    instrument_page = pg1("the financing instrument"),
    currency = T("ISO currency code ('USD', 'EUR', 'UA')."),
    budget_basis_stated = T("The label printed on the total ('Total project cost at appraisal', 'Original commitment', 'Revised amount', 'Actual project cost'). Empty when the figure carries no label."),
    budget_year = T("The approval year, four digits. Empty when the document prints no approval date."),
    budget_year_quote = T("Short exact quote with the approval date ('Date approved: July 27, 2016', 'CEO Endorsement/Approval 10/21/2016'). Empty when budget_year is empty."),
    budget_year_page = pg1("the approval date"),
    instrument_stated = T("The financing instrument(s) exactly as printed on the title page or in the financing table ('SMALL GRANT', 'IDA credit'). Not 'Investment Project Financing', which is a category of World Bank operation."),
    funding_mechanism_portion = T("Instrument types with their shares, joined by ' + ' ('grant (40%) + loan (60%)'). Empty when the split cannot be established from the printed amounts."),
    funder_names = A(items = T(), description = paste("Names of the funding organisations and named trust funds of this project, as the document names them. Never an account or grant number (TF-B4002, IDA-52030) or a fund code (GET): give the fund or organisation it stands for.", NATIONAL)),
    implementor_names = A(items = T(), description = paste("Names of the implementing agencies. Not the borrower or recipient that only signs for the financing, and not the agency that supervises for the funder.", NATIONAL)),
    finance_notes = T("Contradictions between financing tables, counterpart funding that never came, or similar. Empty when none."),
    source_pages = pg()))
  )
}

# --------------------------------------------------------- reading step ----
nar_system <- function(family_label = "", family_traps = "") {
  as.character(ellmer::interpolate(r"---(
You read one passage of the completion report or evaluation of a climate adaptation project in African agriculture, the way a careful analyst does, and you keep one list of the project's results for the whole document. Each call gives you the passage, the results found so far in the document, and the numbered blocks of the passage that print a figure. A block is a paragraph, a bullet with its sub-bullets, or the lines of a small table (separated by //): read each block as a whole.

# What to do with each block
For every figure of a block that reports something the project did or changed, give one item. First compare the figure with the results found so far, then give its role:
- repeat of N: the same achievement with the same figure as result N (a summary, a chapter and an annex state the same result).
- second value of N: another figure for the same indicator as result N (two places that disagree, a rounded or an earlier count). A figure of another indicator on the same subject (staff trained under an outcome indicator and under an output indicator) is a new result, not a second value.
- part of N: a slice of the total N by sex, age, site, district, type of work, crop or item of a list ("of which", "including", "namely", a bracket, sub-bullets, the rows under a total). A part is the same kind of thing as N, and the parts of a total usually add up to it: check.
- other measure of N: the same achievement counted another way (the length of the canals built, the area behind the households served, the workshops behind the people trained). When one figure counts the people or households reached and another the sessions, works or area that reached them, the people are the result and the other figure is its "other measure of".
- new result: an achievement the document presents in its own right and not yet on the list: an indicator, a line of a list of achievements, a headline sentence. When a block gives a total and its breakdown, the total is the new result and the breakdown its parts. A figure for one site or one item (the lighting poles of one oasis, a wall at one site) is a new result of its own, unless the block prints the total it belongs to or it is the same achievement in another unit. Attach a figure to a total only when the total is printed.
- not a result: give the reason.
N is the identifier of a result found so far (R12, N4) or of an earlier item of your answer (i3). Point at a result, never at a part.

# Whose achievement
Only this project's own achievements are results. When a total is followed by the project's share and a partner or "leverage" share, the project's share is the result. A box about another programme, and a figure achieved by an operation of another funder or programme that the document reports (an activation financed by another donor), are not this project's results.

# What is not a result
Targets, plans, baselines and the situation before the project; statistics about the country; the sample or the visits of the evaluation; budgets, costs, disbursements and co-financing; rates of return, "with" and "without" project scenarios and other model outputs (a change reported as measured is a result); ratings, completion rates and rates against a target; dates and durations; numbers of meetings or missions; applications or applicants to a call; attendance at one event; the project's own reports, studies, staff and monitoring system, and the implementation rate of its work plan or monitoring plan; the lines of a long annex list printed under a total or sub-total (only the total and the sub-totals are results).

# Rules of the answer
- Every item has a figure printed in its block. An achievement without a figure is not an item, and a value you computed is not an item.
- When you are unsure whether two figures are the same achievement, treat them as different.

{{family}}
)---", family = .fam(family_label, family_traps)))
}

nar_user <- function(passage_text, page_from, page_to, n_pages, opening = FALSE, results_so_far = "", n_results = 0L,
                     blocks = "", n_blocks = 0L, focus = "", family_note = "") {
  as.character(ellmer::interpolate(r"---(
<passage pages="{{from}}-{{to}}" of="{{n}}">
{{passage}}
</passage>

<results_found_so_far count="{{nr}}">
{{results}}
</results_found_so_far>

<blocks_with_a_figure count="{{nb}}">
{{blocks}}
</blocks_with_a_figure>

<task>
{{opening}}Give the items of these blocks, and list the blocks without a result.{{focus}}{{note}}
</task>
)---", from = page_from, to = page_to, n = n_pages, passage = passage_text, nr = n_results, results = results_so_far,
    nb = n_blocks, blocks = blocks,
    opening = if (opening) "These are the opening pages, read last: a figure here is usually a repeat of a result found so far; give it as new only when it is not on the list. " else "",
    focus = if (nzchar(.s(focus))) paste0(" This document covers several projects; only ", focus, " counts.") else "",
    note = if (nzchar(.s(family_note))) paste0("\n\nIn this document family: ", family_note) else ""))
}

# ---------------------------------------------------- intervention pass ----
int_system <- function(family_label = "", family_traps = "") {
  as.character(ellmer::interpolate(r"---(
You read the completion report or evaluation of one climate adaptation project in African agriculture. Your subject is what the project implemented and where: its adaptation interventions, the places where they were carried out, and the results reported for each.
{{evidence}}
# Places
Places named only as travel stops, comparison or control sites, ministry office addresses or geographic context (rivers, borders, climate zones) are not places where the project worked.

{{family}}
)---", evidence = P_EVIDENCE, family = .fam(family_label, family_traps)))
}

int_user <- function(doc_text, group, focus = "", family_note = "", context = "") {
  as.character(ellmer::interpolate(r"---(
<document>
{{doc}}
</document>
{{context}}
<task part="{{group}}">
{{focus}}{{task}}{{note}}
</task>
)---", doc = doc_text, group = group, context = .ctx(context),
    focus = if (nzchar(.s(focus))) paste0("This document covers several programmes. Answer only for ", focus,
      ": leave out the sites, rows and results of the others, and check each entry, because a place of another programme in this document must not appear.\n\n") else "",
    task = trimws(INT_TASKS[[group]]),
    note = if (nzchar(.s(family_note))) paste0("\n\n## In this document family\n", family_note) else ""))
}

INT_TASKS <- list(

locations = r"---(
## Goal
List every distinct named place in Africa where this project implemented adaptation interventions or reached beneficiaries.

## Rules
- Read the whole document: component descriptions, results sections, annex site lists, map captions and tables.
- Give each place once, at every level the document names it: a named village and its district are two entries. Include the country when the document works at country level, and give the country when a line of work covered the whole country ("in all 10 districts", "nationwide").
- A place named with a figure of the project ("642 ha in Lunga Local Forest", "the nursery at Damerjog") is a place of the project: list each one.
- A place counts only where the project implemented something. Places that are only the subject of a study, plan, strategy or proposal the project prepared (the lakes of a water use master plan, the districts of a funding proposal) are not places of the project.
- Places the evaluators visited or surveyed are places of the project when the text shows the project worked there (demonstration sites visited, perimeters where works were completed). Leave out venues, offices and towns where only meetings were held, comparison sites, capital cities named as ministry seats, other projects' sites, and geographic context.
- A name is a place name: not a level word alone ("Zoba", "the regions", "project sites"), not a phrase ("initially 8 counties", "national reach"), and not an organisation, even one that carries a place ("Sinda Women's Association", "Lesotho Meteorological Services").
- Write each place once under one spelling, even when the document spells it in several ways.

## Where sites are listed
World Bank completion reports: the data sheet, the component descriptions and the results annex, and footnotes. AfDB completion reports: the project area paragraph, the output list and the beneficiary table. GEF, GCF and Adaptation Fund evaluations: the methodology and site chapters and the annex site lists. Portal forms rarely name sites. The complete list is often in a table: a beneficiaries table whose column headings are districts, a table of works by commune, village or perimeter, a table of committee members by site, or the schedule of field visits.
)---",

interventions = r"---(
## Goal
List the project's interventions, and say which results belong to each.

## What an intervention is
A component or a distinct line of work of the project for adaptation: what the project did under one heading for one purpose (irrigation and water infrastructure; climate-smart practices through farmer groups; research and seed systems; weather and market information; index insurance; capacity building of institutions). Twenty training sessions are one intervention, and so are the dams, canals and wells of a water component. Most projects have three to eight interventions. Follow the document's own components. Split a component into lines of work only when the document reports results for each line separately (the members of the compost cooperatives, of the seed cooperatives); otherwise keep it as one intervention. Work through the component descriptions, the results sections, the results framework and the annexes.

## Rules
1. One entry per intervention. When the document reports the same intervention separately for several places, give one entry per place; when places are only treated together, one entry naming all of them.
2. An intervention's places are the places where that line of work was carried out. A line of work (cookstoves, training, grants) does not take the sites of another line of work (named forests, demonstration sites); when its places are not named, give the area or country the document gives for it.
3. An intervention without a reported result is still an entry, with an empty results list.
4. Only Africa: an intervention carried out only outside Africa is not listed.
5. Fields named "_stated" and "_quote" are copied word for word from the document, in its language: the same words in the same order. Words left out inside a passage are replaced by ' ... '. Never reword, summarise or join words from different places without ' ... '. A program checks every passage against the page text; a passage that is not printed is removed. Up to 50 words for "_stated" fields.
6. Location names: the place name only, without country in brackets, administrative word or count; several places joined by "; ", under the same name as in the list of locations. For work over the whole country, give the country. For a study, plan or proposal about places, give the country and name those places in intervention_notes.

## Places already identified
When a list of locations already identified is given above, every place on it where the document says what was done or achieved appears in at least one intervention, under the same name. A place you leave out is named in intervention_notes with the reason.

## Results
The numbered list of results already extracted, when it is given above, comes mainly from the indicator tables and misses much of what the narrative reports.
- In result_refs, give the numbers of the results on that list that the intervention produced. Each result belongs to at most one intervention; a result reported for the whole project (total beneficiaries, an objective-level indicator) belongs to none.
- A result goes to the most specific intervention its quote names: when a component is split into lines of work, the result of one line goes to that line, not to the component ("the compost production involved three cooperatives for a total of 411 members" goes to compost production). An intervention left without a result while its results sit under another is an error.
- Then read the intervention's narrative (the component's achievements, the efficacy text, boxes and annexes about it) and add in "results" every achieved result with a number that is not on the list: people reached, registered, insured or trained; areas, works and equipment; yields, incomes, prices, time or cost savings. A figure already on the list is referenced by its number, not written again. When no list is given, list all the results of the intervention.
- A result is a quantity the project delivered or changed. Every result has a number printed in its quote. When one figure counts the people or households reached and another the sessions, works or area that reached them, the people are the result.
- Not results: durations and dates; the evaluation's own numbers; applications or applicants to a call; the implementation rate of the work plan or monitoring plan; staffing and administrative counts; budgets, disbursements and money other than the income, prices, revenue or savings of beneficiaries; figures of a predecessor programme or of an operation of another funder or programme; people compensated or resettled under safeguards; ratings; a count of places that only says where the project worked; the project's own reports, baseline study, publicity, study tours, meetings and monitoring system; the lines of a long annex list printed under a total or sub-total (only the total and the sub-totals).
- Mark each figure as achieved, target, baseline, planned, estimate or context: only an achieved value is a result, and its baseline and target go on the same entry.
- AfDB tables print numbers with three decimals: "7,520.000" is 7520 and "3.600" is 3.6.
)---"
)

int_groups <- function() {
  T <- ellmer::type_string; E <- ellmer::type_enum; A <- ellmer::type_array; O <- ellmer::type_object; I <- ellmer::type_integer
  list(
  locations = list(task = INT_TASKS$locations, type = O(
    locations = A(description = "One entry per distinct named place where the project worked.",
      items = O(
        name = T("The place name only, as printed ('Kiboga', not 'Kiboga district' or 'Kiboga (Uganda)'); for a country, the country name. A group named only by a count ('20 pilot villages') is not a place name: give the named places, or nothing."),
        level_stated = T("The level in the document's words (village, ksar, douar, commune, perimeter, site, district, county, kebele, province, region, watershed, forest, country), or the kind of place its name gives ('Lunga Local Forest': forest). Empty when the document never says."),
        country = T("Country of the place."),
        page = I("Page where the place is first named as a site of the project."))),
    enumeration_notes = T("One sentence on the lists found and where ('14 pilot villages listed in Annex 3, p. 61'). Empty when trivial."),
    project_beneficiary_stated = T("The document's own statement of who the project benefits, quoted exactly (a direct-beneficiaries indicator, a beneficiary table, a 'the project targets X' sentence). It names the group, not the institution delivering the work. Empty only when the document never says who benefits."),
    project_beneficiary_page = I("Page of that statement. 0 when none."),
    source_pages = pg())),

  interventions = list(task = INT_TASKS$interventions, type = O(
    interventions = A(description = "One entry per intervention (per place when the document reports places separately).",
      items = O(
        intervention_stated = T("What was implemented, copied word for word from the document (passages joined by ' ... '), up to 50 words."),
        intervention_quote = T("Short exact quote describing this intervention."),
        intervention_page = I("Page of that quote."),
        locations = T("Name(s) of the places of this intervention, joined by '; '. Empty when the document ties it to no place."),
        countries = T("Country or countries of these places, joined by '; '."),
        subsector_stated = T("The agricultural domain of this intervention, as a phrase copied word for word from the document ('irrigated crops', 'small ruminants', 'fish farming'). Empty when the document names none."),
        rationale_climate = T("The climatic stressor or benefit this intervention responds to, quoted (up to 50 words). Empty when none is stated for it."),
        rationale_nonclimate = T("The non-climatic stressor or benefit this intervention responds to, quoted (up to 50 words). Empty when none is stated."),
        rationale_stated = T("The reason for this intervention as the document gives it, quoted (up to 50 words). Empty when none is stated."),
        rationale_page = I("Page of the rationale. 0 when none."),
        target_beneficiary_stated = T("Who ultimately benefits from this intervention, copied word for word from a passage that shows them reached, trained, supported or receiving. A ministry or project team is the channel, not the beneficiary. Empty when none."),
        target_beneficiary_page = I("Page of that passage. 0 when none."),
        GESI_stated = T("How gender or social inclusion is considered in this intervention, copied word for word from the document (quotas, women-only groups, adapted training, youth targeting; passages joined by ' ... '). Empty when nothing is said."),
        GESI_groups = T("Social groups this intervention targets from an inclusion perspective, as named, joined by '; '. Empty when none."),
        GESI_page = I("Page of the GESI passage. 0 when none."),
        result_refs = A(items = I(), description = "Numbers ([R..]) of the results on the list of results already extracted that this intervention produced. Empty list when none or when no list was given."),
        results = A(description = "Achieved results of this intervention with a number that are not on the list. Empty list when the narrative adds none.",
          items = O(
            result_stated = T("One sentence a reader understands without the document: what was achieved, the value with its unit, for whom or where, and when, in the document's words, up to 50 words. For a table row, name the indicator and say whether the value is the end-of-project, mid-term or a dated value, with the target when given. Never a copied table row or a pointer word."),
            result_quote = T("The row or sentence that prints this result, copied exactly (up to 40 words), containing the value as printed."),
            value = T("One number as digits, with the decimals the document gives: 2829 for '2,829'; 4700000 for '4.7 million'; 43 for '43 percent'."),
            value_qualifier = T("Qualifying word printed with the figure ('about', 'over', 'more than', 'approximately', 'estimated', 'environ'). Empty when exact."),
            unit_stated = T("What the value counts and what happened to it, in the document's words ('farmers trained', 'hectares restored', 'boreholes drilled'); for a percentage, % followed by what it is a percentage of. Never a clause of figures."),
            baseline = T("Baseline of the same indicator as digits, when printed as the baseline. Empty otherwise."),
            target = T("Target of the same indicator as digits, when printed as the target. Empty otherwise."),
            year = T("Year the value was measured or reported, when printed. Empty otherwise."),
            value_type = E(values = c("achieved", "target", "baseline", "planned", "estimate", "context"), description = "achieved = an actual value at the latest date reported (the only kind that is a result); target; baseline; planned = a design figure; estimate = a projection or economic-analysis figure; context = a statistic about the place, not the project."),
            category = E(values = c("reach_people", "physical_quantity", "effect_rate", "institutional", "other"), description = "reach_people = people, households, farmers, jobs or trainees; physical_quantity = land, water, production, animals, length or structures; effect_rate = a percentage, rate, yield, income or other measure of change; institutional = plans, policies, agreements, committees, systems; other."),
            disaggregated = T("Values of this result for specific groups as 'group: value' pairs joined by '; '. Empty when none."),
            methodology_stated = T("How the result was assessed, copied word for word from the document. Empty when not stated."),
            evidence_source_stated = T("The data or documents the result comes from, as named. Empty when not stated."),
            page = I("Page where the result is printed.")))
      )),
    intervention_notes = T("Caveats affecting the list (double counting across places, contradictory site lists, data-quality warnings), briefly. Empty when none."),
    source_pages = pg()))
  )
}

`%||%` <- function(a, b) if (is.null(a)) b else a
