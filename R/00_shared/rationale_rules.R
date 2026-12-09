##############################################################################
# rationale_rules.R - which quoted passages may stand as a rationale.
#
# Moved out of 06_harmonise/harmonize.R on 23 Nov 2026 so that the intervention
# sheet is cleaned by the same rules as the project sheet (Zambia GEF 9213: seven
# of fifteen intervention rationales quoted an achievement, an activity or an aim).
# A rationale passage gives a reason: the problem the project or intervention
# answers. Text in, decision out, no model call.
##############################################################################

.rr_sq <- function(x) trimws(gsub("\\s+", " ", as.character(x)))

# s2-v1.8 (20 Nov 2026, test of the rationale prompt on 12 documents): a rationale passage gives a reason. Where the
# document states none, the model filled the fields with the objective, a component, an aim or what the project did
# (Comoros: "- The project restored 2,737 hectares"). Such a passage is not kept, with a note.
.rat_bad <- function(x, obj, problem_field) {
  t <- tolower(.rr_sq(x)); o <- tolower(.rr_sq(obj))
  if (!nzchar(t) || t == "not reported") return("")
  if (nzchar(o) && (t == o || (nchar(t) > 40 && nchar(o) > 40 && (grepl(substr(o, 1, 60), t, fixed = TRUE) || grepl(substr(t, 1, 60), o, fixed = TRUE)))))
    return("it is the objective statement")
  if (grepl("^\\W*the (overall |overarching |main |general |development )?(project('s)? )?(development )?objectives? (of the project )?(is|are|was|were)\\b", t, perl = TRUE))
    return("it is the objective statement")
  # s2-v1.9 (run 18, Eritrea and Gambia): "The overall goal of this Programme was ...", "The SPCR has the objectives of ..."
  if (grepl("^\\W*the (overall |overarching |main |general |ultimate )?(goal|aim|purpose)s? of (this|the) (project|programme|program)\\b|\\b(has|had) the (overall |main )?(objectives?|goals?|aims?) of\\b", t, perl = TRUE))
    return("it is the objective statement")
  if (grepl("^\\s*(-|•|\\(?[ivx]+\\)|component [0-9])", t, perl = TRUE)) return("it is a list item or a component, not a reason")
  if (grepl("\\b(the project|this project|it)\\s+(has\\s+|had\\s+)?(restored|established|built|constructed|trained|reached|supported|provided|implemented|achieved|installed|planted|developed|rehabilitated|distributed)\\b", t, perl = TRUE))
    return("it reports what the project did")
  # s2-v1.9 (run 18): an achievement with another subject ("The technical studies ... have improved the information base",
  # "Completed water harvesting infrastructure has proven effective", "rainwater harvesting systems are supporting irrigation")
  if ((grepl(paste0("\\b(has|have) (improved|proven|enabled|strengthened|contributed|benefit+ed|helped)\\b|\\b(is|are) (supporting|helping|enabling|improving|contributing)\\b|^\\W*completed\\b|",
                    "\\bnot only (assisted|helped|improved|enhanced|contributed)\\b|\\bwith farmers (establishing|planting|adopting)\\b"), t, perl = TRUE)) &&
      !grepl("\\b(has|have) not\\b", t, perl = TRUE))
    return("it reports what was achieved")
  # a lesson or a recommendation of the evaluation (Eritrea: "Hence, it is important to increase investments ...")
  if (grepl("\\b(hence|therefore|thus),? it is (important|necessary|recommended)\\b|\\blessons? learn|\\bit is recommended\\b", t, perl = TRUE))
    return("it is a lesson or a recommendation, not the situation before the project")
  # a finding of the evaluation on the project's own work (Ethiopia: "Private Sector Engagement: Engagement remained small-scale")
  if (grepl("^\\W*[a-z /&-]{3,40}: (engagement|implementation|uptake|coordination|participation|progress|delivery) (remained|was|has been|is)\\b", t, perl = TRUE))
    return("it is a finding of the evaluation on the project")
  if (problem_field && grepl("^\\W*the (overall |main )?(aim|goal|purpose)\\b|\\bobjectives? (is|are|was|were) to\\b|\\b(had|has) a (dual |twofold |double )?purpose\\b|\\bpurpose (was|is) to\\b", t, perl = TRUE))
    return("it states an aim, not the problem")
  # s2-v1.9 (run 18, Eritrea "It also focused on building capacity", Gambia "it targeted improving the information base")
  if (problem_field && grepl("\\b(it|the project|the programme|the program|the design( of the project)?)( also)? (targeted|focused on|aimed (at|to)|sought to)\\b", t, perl = TRUE))
    return("it states what the project aimed at, not the problem")
  ""
}
# s2-v1.9 (run 18): what the project does is not why it was needed (Morocco "To achieve these objectives, the project
# provides for ...", Kenya "The KCSAP brought together components to enable ...")
RAT_APPROACH_RX <- paste0("^\\W*to achieve (these|this|the) objectives?\\b|\\b(the project|this project|it) (provides for|will (provide|support|finance|establish))\\b|",
                          "\\bbrought together\\b[^.]{0,40}\\bcomponents?\\b|\\b(comprises?|consists? of)\\b[^.]{0,30}\\bcomponents?\\b|",
                          "\\b(it|the project|this project|the programme|the program)( also)? (focused on|targeted|aimed to|aims to|sought to|seeks to|carries out|carried out)\\b")
# 23 Nov 2026 (intervention sheet): a climatic rationale names a climatic hazard or condition. "management of fires
# through community-led fire management planning" and "to produce ... estimates of emissions reductions" name none.
RAT_CLIMATE_CUE <- paste0("climat|drought|flood|rainfall|\\brains?\\b|precipitation|temperature|weather|cyclone|storm|",
                          "sea[- ]level|heat ?wave|dry spell|dry season|seasonal (water )?shortage|aridity|\\barid\\b|desertification|el ni|la ni|sécheresse|inondation|pluvio")
# Each passage of a field (passages are joined by "...") is judged on its own: a bad passage is removed and the
# others stay. For the project rationale, a passage already quoted as the climatic or non-climatic problem is removed.
# climate_cue = TRUE (intervention sheet, climatic field): a field that names no climatic hazard anywhere is
# removed too. The test is on the whole field: "..." also marks a cut inside one sentence ("The Volcanoes Region
# ... is one of the most climate vulnerable regions"), so a fragment is not judged alone.
# obj_label: what `obj` is, for the note ("the objective statement", "the intervention's own description").
.rat_clean <- function(x, obj, problem_field, other = character(0), climate_cue = FALSE, obj_label = "the objective statement") {
  if (!nzchar(.rr_sq(x)) || tolower(.rr_sq(x)) == "not reported") return(list(value = x, why = ""))
  seg <- trimws(strsplit(.rr_sq(x), "\\s*(\\.\\.\\.|…)\\s*")[[1]]); seg <- seg[nzchar(seg)]
  no_cue <- climate_cue && !grepl(RAT_CLIMATE_CUE, tolower(.rr_sq(x)), perl = TRUE)
  keep <- character(0); why <- character(0)
  for (s in seg) {
    w <- .rat_bad(s, obj, problem_field)
    if (identical(w, "it is the objective statement") && nzchar(.rr_sq(obj)) && .rr_sq(tolower(s)) != "" &&
        grepl(substr(tolower(.rr_sq(s)), 1, 60), tolower(.rr_sq(obj)), fixed = TRUE)) w <- paste("it is", obj_label)
    ls <- tolower(s)
    if (!nzchar(w) && length(other) && any(vapply(other, function(o) nzchar(o) && grepl(substr(ls, 1, 80), tolower(.rr_sq(o)), fixed = TRUE), logical(1))))
      w <- "the passage is already quoted as the climatic or non-climatic problem"
    if (!nzchar(w) && !problem_field && grepl(RAT_APPROACH_RX, ls, perl = TRUE)) w <- "it describes what the project does, not why it was needed"
    if (!nzchar(w) && no_cue) w <- "it names no climatic hazard or condition"
    if (nzchar(w)) why <- c(why, paste0(w, " (\"", substr(s, 1, 70), "\")")) else keep <- c(keep, s)
  }
  list(value = paste(keep, collapse = " ... "), why = paste(why, collapse = "; "))
}
